# How a notice reaches its people, once, after a member has read it.
module GuestNotice::Sending
  extend ActiveSupport::Concern

  included do
    has_many :batches, class_name: "GuestNotice::Batch", dependent: :destroy
    has_many :deliveries, class_name: "GuestNotice::Delivery"
    belongs_to :sent_by, class_name: "Member", optional: true
  end

  def sent? = sent_at.present?

  # The bookings and the contacts with an address, and of them those whom mail reaches now.
  def with_address
    @_with_address ||= recipients.includes(:attendees, :products, payments: :refunds).select(&:email_address) + families.includes(:identity).to_a
  end

  def reached_now = with_address.select { PostmarkGateway.reaches? it.email_address }

  # They have to be told in another way.
  def without_address = recipients.where(email_address: nil).where.not(contact_id: nil)

  def sending_mark
    listed = sessions
    said = listed.map { [GuestNotice::Facts.of(it).to_column, it.name] }
    said << listed.map { [it.live_editions.map(&:id).sort, it.sign_up_opens_at, it.sign_up_closes_at, it.rates.map { |rate| [rate.category, rate.name, rate.price] }] } if to_families_alone?
    Digest::SHA256.hexdigest [kind, body_ca, body_ja, said, reached_now.map(&:id).sort, PostmarkGateway.reaches_everybody?].to_json
  end

  # Why it cannot be sent, by the names of gestio.guest_notices.obstacles.
  def obstacles
    return [:decided] if decided?

    [
      (:late if late?),
      (:cancelled if activity&.cancelled? && !cancellation? && !message?),
      *(missing_pages if to_families_alone?),
      *languages_without_words.map { :"no_text_#{it}" },
      (:nobody if reached_now.empty?)
    ].compact
  end

  # False when something is in the way, or is not what the member saw.
  def send_out(by:, seen:)
    with_lock do
      @_with_address = nil
      about.reload
      next false if obstacles.any? || sending_mark != seen

      reached_now.each_slice(PostmarkGateway::LARGEST_BATCH) do |recipients|
        batches.create!.fill(recipients.map { {guest_notice_id: id, booking_id: (it.id if it.is_a?(Booking)), contact_id: (it.id if it.is_a?(Contact))} })
      end
      update! sent_at: Time.current, sent_by: by, for_everybody: PostmarkGateway.reaches_everybody?, facts_sent: calendar? ? facts_of_sessions : GuestNotice::Facts.of(activity).to_column
      tasks.undone.each { it.finish by: }
      true
    end
  end

  def still_true?
    case kind
    when "message" then true
    when "cancellation" then activity.cancelled?
    when "calendar" then sessions.any? && facts_of_sessions == facts_sent.select { |_, facts| facts["ends_at"].in_time_zone.future? }
    else !activity.cancelled? && !late? && GuestNotice::Facts.from(facts_sent).same?(GuestNotice::Facts.of(activity))
    end
  end

  # Nor will it. Of a mail whose answer was lost nobody knows.
  def reached_nobody?
    sent? && deliveries.includes(:batch).none? { it.sent? || (it.waiting? && (it.batch.left_at || still_true?)) }
  end

  private

  def late? = ((reminder? || details?) && activity.starts_at.past?) || (change? && activity.finished?)

  # What a member wrote in one language has to reach those who read the other one too.
  def languages_without_words
    bodies.any? ? languages - bodies.keys : []
  end

  # What the mail says has to be on the site, in the language of each one.
  def missing_pages
    listed = sessions
    return [:no_sessions] if listed.empty?
    return [:no_page] if !Activity.on_site? || listed.any? { !it.visible? || (details? && !it.details?) }

    (languages - listed.map { |session| session.live_editions.map(&:language) }.reduce(:&)).map { :"no_page_#{it}" }
  end

  def languages = with_address.map { self.class.language_of(it) }.uniq.sort

  # As the database gives it back.
  def facts_of_sessions = sessions.to_h { [it.id, GuestNotice::Facts.of(it).to_column] }
end
