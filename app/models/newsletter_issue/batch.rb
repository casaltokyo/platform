# The mails of an issue that leave in one request. Once it has left, it never leaves again: when its answer was
# lost, Postmark is asked which of its mails it has.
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
    stay
    raise
  end

  # Those that still want it, marked as gone before the request: a server that stops in the middle must not
  # begin again.
  def leave_with(candidates)
    transaction do
      mark_as_left Time.current
      wanted = deliveries.waiting.where(id: candidates).select(&:wanted?)
      deliveries.waiting.where.not(id: wanted).update_all state: "skipped", updated_at: Time.current
      wanted
    end
  end

  def stay = mark_as_left(nil)

  # Only for the worker that has the row.
  def mark_as_left(time)
    raise ClaimLost unless self.class.in_progress.where(id:, claimed_at:).update_all(left_at: time, updated_at: Time.current) == 1
    self.left_at = time
    clear_attribute_changes %i[left_at]
  end

  def keep(answered)
    others = answered.reject do |delivery, answer|
      next delivery.update!(state: "sent", message_id: answer.message_id) if answer.accepted?
      delivery.update!(state: "refused", refusal: answer.code) if answer.undeliverable?
    end
    # The fault is in our account, and these can leave when it is solved.
    raise ApplicationGateway::Refused, "Postmark: #{others.map { |_, answer| answer.code }.uniq.sort.join(", ")}" if others.any?
  end

  def look_up
    found = PostmarkGateway.current(part: :newsletter).find_batch(id, stream: newsletter_issue.stream)
    deliveries.waiting.each { it.update! state: "sent", message_id: found[it.id] if found.key? it.id }
    missing = deliveries.waiting.count
    raise ApplicationGateway::Unavailable.because(:unclear_deliveries, count: missing) if missing.positive?
  end
end
