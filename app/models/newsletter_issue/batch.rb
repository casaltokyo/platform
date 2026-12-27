# The mails of an issue that leave in one request. A mail that may have arrived is never sent again: when the
# answer was lost, Postmark is asked which of them it has.
class NewsletterIssue::Batch < ApplicationRecord
  include Claimable

  belongs_to :newsletter_issue
  has_many :deliveries, class_name: "NewsletterIssue::Delivery", dependent: :delete_all

  private

  def work = left_at ? look_up : send_out

  def send_out
    # Before the last look at who still wants it, because making the mails takes a while.
    mails = deliveries.waiting.includes(:newsletter_issue, :edition, :other_edition, contact: :identity).select(&:wanted?).to_h { [it, it.mail] }
    leaving = leave_with(mails.keys)
    return if leaving.empty?

    answers = PostmarkGateway.current(part: :newsletter).deliver_all(mails.values_at(*leaving))
    raise PostmarkGateway::AnswerLost, "Postmark: #{answers.size}/#{leaving.size}" unless answers.size == leaving.size

    keep leaving.zip(answers)
  rescue PostmarkGateway::AnswerLost
    raise
  rescue ApplicationGateway::Failure
    settle left_at: nil
    raise
  end

  # Those that still want it, marked as gone before the request: a server that stops in the middle must not
  # begin again.
  def leave_with(candidates)
    transaction do
      settle left_at: Time.current
      wanted = deliveries.waiting.where(id: candidates).select(&:wanted?)
      deliveries.waiting.where.not(id: wanted).update_all state: "skipped", updated_at: Time.current
      wanted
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
    found = PostmarkGateway.current(part: :newsletter).find_batch(id, stream: newsletter_issue.stream)
    deliveries.waiting.each { it.update! state: "sent", message_id: found[it.id] if found.key? it.id }
    missing = deliveries.waiting.count
    raise ApplicationGateway::Unavailable.because(:unclear_deliveries, count: missing) if missing.positive?
  end
end
