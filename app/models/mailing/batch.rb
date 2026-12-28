# The mails that leave in one request. A mail that may have arrived is never sent again: when the answer was
# lost, Postmark is asked which of them it has.
#
# The model has the column left_at and has_many :deliveries, each of them a Mailing::Delivery. It defines stream,
# part, for_everybody?, which says whether its people were chosen while mail left for everybody, and to_write, the
# deliveries that wait with what their mails need.
module Mailing::Batch
  extend ActiveSupport::Concern

  include Claimable

  # rows says of each delivery all but its batch. Saved with the batch, before its work can begin.
  def fill(rows) = deliveries.insert_all!(rows.map { {id: SecureRandom.uuid_v7(extra_timestamp_bits: 12), **it} })

  private

  def work = left_at ? look_up : send_out

  def send_out
    stop_if_mail_is_off

    # Before the last look at who still wants it, because making the mails takes a while.
    mails = to_write.select(&:wanted?).to_h { [it, it.mail] }
    leaving = leave_with(mails)
    return if leaving.empty?

    answers = PostmarkGateway.current(part:).deliver_all(leaving.values)
    raise PostmarkGateway::AnswerLost, "Postmark: #{answers.size}/#{leaving.size}" unless answers.size == leaving.size

    keep leaving.keys.zip(answers)
  rescue PostmarkGateway::AnswerLost
    # Asking Postmark gets all its tries, also after the last one of sending.
    settle attempts: 1
    raise
  rescue ApplicationGateway::Failure
    settle left_at: nil
    raise
  end

  # Whoever turns mail off to stop a sending has not decided that these people never get it.
  def stop_if_mail_is_off
    raise ApplicationGateway::Refused.because(:mail_turned_off) if for_everybody? && !PostmarkGateway.reaches_everybody?
  end

  # The mails of those that still want it, marked as gone before the request: a server that stops in the middle
  # must not begin again. What was true when the mails were made can have changed.
  def leave_with(mails)
    transaction do
      settle left_at: Time.current
      stop_if_mail_is_off
      wanted = deliveries.waiting.where(id: mails.keys).select(&:wanted?)
      deliveries.waiting.where.not(id: wanted).update_all state: "skipped", updated_at: Time.current
      wanted.to_h { |delivery| [delivery, (mails[delivery].to == [delivery.recipient.email_address]) ? mails[delivery] : delivery.mail] }
    end
  end

  def keep(answered)
    answered.each do |delivery, answer|
      if answer.accepted?
        delivery.update! state: "sent", message_id: answer.message_id
      elsif answer.undeliverable?
        delivery.update! state: "refused", refusal: answer.code
      end
    end
    codes = answered.map(&:last).reject { it.accepted? || it.undeliverable? }.map(&:code)
    # The fault is in our account, and these can leave when it is solved.
    raise ApplicationGateway::Refused, "Postmark: #{codes.uniq.sort.join(", ")}" if codes.any?
  end

  def look_up
    found = PostmarkGateway.current(part:).find_batch(id, stream:)
    deliveries.waiting.each { it.update! state: "sent", message_id: found[it.id] if found.key? it.id }
    missing = deliveries.waiting.count
    raise ApplicationGateway::Unavailable.because(:unclear_deliveries, count: missing) if missing.positive?
  end
end
