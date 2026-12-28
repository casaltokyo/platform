# The mails of an issue that leave in one request. A mail that may have arrived is never sent again: when the
# answer was lost, Postmark is asked which of them it has.
class NewsletterIssue::Batch < ApplicationRecord
  include Claimable

  belongs_to :newsletter_issue
  # What its people receive, and so the stream it leaves in. Of the first issue there is a batch for each subject,
  # because Postmark refuses whoever left the subject of a stream.
  enum :subject, Subscription::SUBJECTS.index_by(&:itself), scopes: false, instance_methods: false
  has_many :deliveries, class_name: "NewsletterIssue::Delivery", dependent: :delete_all

  def stream = PostmarkGateway.stream_of(subject)

  private

  def work = left_at ? look_up : send_out

  def send_out
    stop_if_mail_is_off

    # Before the last look at who still wants it, because making the mails takes a while.
    mails = deliveries.waiting.includes(:newsletter_issue, :batch, :edition, :other_edition, contact: :identity).select(&:wanted?).to_h { [it, it.mail] }
    leaving = leave_with(mails)
    return if leaving.empty?

    answers = PostmarkGateway.current(part: :newsletter).deliver_all(leaving.values)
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
    raise ApplicationGateway::Refused.because(:mail_turned_off) if newsletter_issue.sent? && !PostmarkGateway.reaches_everybody?
  end

  # The mails of those that still want it, marked as gone before the request: a server that stops in the middle
  # must not begin again. What was true when the mails were made can have changed.
  def leave_with(mails)
    transaction do
      settle left_at: Time.current
      stop_if_mail_is_off
      wanted = deliveries.waiting.where(id: mails.keys).select(&:wanted?)
      deliveries.waiting.where.not(id: wanted).update_all state: "skipped", updated_at: Time.current
      wanted.to_h { |delivery| [delivery, (mails[delivery].to == [delivery.contact.email_address]) ? mails[delivery] : delivery.mail] }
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
    found = PostmarkGateway.current(part: :newsletter).find_batch(id, stream:)
    deliveries.waiting.each { it.update! state: "sent", message_id: found[it.id] if found.key? it.id }
    missing = deliveries.waiting.count
    raise ApplicationGateway::Unavailable.because(:unclear_deliveries, count: missing) if missing.positive?
  end
end
