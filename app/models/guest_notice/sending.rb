# How a notice reaches its people, once, after a member has read it.
module GuestNotice::Sending
  extend ActiveSupport::Concern

  included do
    has_many :batches, class_name: "GuestNotice::Batch", dependent: :destroy
    has_many :deliveries, class_name: "GuestNotice::Delivery"
    belongs_to :sent_by, class_name: "Member", optional: true
  end

  def sent? = sent_at.present?

  # Those with an address, and of them those whom mail reaches now.
  def with_address = @_with_address ||= recipients.includes(:attendees, :products, payments: :refunds).select(&:email_address)
  def reached_now = with_address.select { PostmarkGateway.reaches? it.email_address }

  # They have to be told in another way.
  def without_address = recipients.where(email_address: nil).where.not(contact_id: nil)

  def sending_mark
    Digest::SHA256.hexdigest [kind, body_ca, body_ja, GuestNotice::Facts.of(activity).to_column, activity.name, reached_now.map(&:id).sort, PostmarkGateway.reaches_everybody?].to_json
  end

  # Why it cannot be sent, by the names of gestio.guest_notices.obstacles.
  def obstacles
    return [:decided] if decided?

    [
      (:late if late?),
      (:cancelled if activity.cancelled? && (reminder? || change?)),
      *languages_without_words.map { :"no_text_#{it}" },
      (:nobody if reached_now.empty?)
    ].compact
  end

  # False when something is in the way, or is not what the member saw.
  def send_out(by:, seen:)
    with_lock do
      @_with_address = nil
      activity.reload
      next false if obstacles.any? || sending_mark != seen

      reached_now.each_slice(PostmarkGateway::LARGEST_BATCH) do |bookings|
        batches.create!.fill(bookings.map { {guest_notice_id: id, booking_id: it.id} })
      end
      update! sent_at: Time.current, sent_by: by, for_everybody: PostmarkGateway.reaches_everybody?, facts_sent: GuestNotice::Facts.of(activity).to_column
      tasks.undone.each { it.finish by: }
      true
    end
  end

  def still_true?
    case kind
    when "message" then true
    when "cancellation" then activity.cancelled?
    else !activity.cancelled? && !late? && GuestNotice::Facts.from(facts_sent).same?(GuestNotice::Facts.of(activity))
    end
  end

  # Nor will it. Of a mail whose answer was lost nobody knows.
  def reached_nobody?
    sent? && deliveries.includes(:batch).none? { it.sent? || (it.waiting? && (it.batch.left_at || still_true?)) }
  end

  private

  def late? = (reminder? && activity.starts_at.past?) || (change? && activity.finished?)

  # What a member wrote in one language has to reach those who read the other one too.
  def languages_without_words
    bodies.any? ? with_address.map(&:language).uniq.sort - bodies.keys : []
  end
end
