# What the families of the Patufets are told: the calendar of a term, the details of each session, and what changes in a
# session that they had been told of. It is the same for all of them and names nobody, because they forward it. Those who
# signed up for the session get the one with their booking instead.
module GuestNotice::ToFamilies
  extend ActiveSupport::Concern

  KINDS = %w[calendar details]
  PREPARE_BEFORE = 14

  included do
    belongs_to :term, optional: true, inverse_of: :guest_notices

    validates :activity, absence: true, if: :calendar?
    validates :term, presence: true, if: :calendar?
  end

  class_methods do
    # A contact can have said none.
    def language_of(recipient) = recipient.language || I18n.default_locale.to_s

    # The one of a term or of a session that nobody has decided about, or a new one. Whoever asks for it is about to read
    # it, so it needs no task.
    def waiting_for(about, kind)
      about.with_lock { about.guest_notices.undecided.where(kind:).first || about.guest_notices.create!(kind:) }
    end

    # Whether the families know of a session, from what was sent to them until a moment or from another one.
    def families_know?(activity, sent_at: nil)
      sent = where(kind: "details", activity:).or(calendar).where.not(sent_at: nil)
      sent = sent.where(sent_at:) if sent_at
      sent.any? { it.speaks_of?(activity) && !it.reached_nobody? }
    end

    def families_hear?(activity, kind, from: nil)
      case kind
      when "details" then activity.for_families?
      when "change" then activity.for_families? && families_know?(activity, sent_at: from...activity.moved_at)
      when "cancellation" then activity.for_families? && families_know?(activity)
      else false
      end
    end

    # Once for each session that is near. One that a member began and left waits for an approval too.
    def prepare_details
      Activity.of_terms.details.not_cancelled.where(starts_at: Time.current..PREPARE_BEFORE.days.from_now.end_of_day).find_each do |activity|
        activity.with_lock do
          notice = activity.guest_notices.details.first || (activity.guest_notices.create!(kind: "details") if Contact.hearing_of_patufets.exists?)
          notice.ask_for_approval if notice && !notice.decided? && notice.tasks.none?
        end
      end
    end
  end

  def about = activity || term
  def to_families_alone? = kind.in?(KINDS)
  def to_families? = calendar? || self.class.families_hear?(activity, kind, from: signed_up_from)

  # Whoever signed up after a change knows already.
  def families
    return Contact.none unless to_families?
    return Contact.hearing_of_patufets if to_families_alone?

    told = [recipients, (activity.bookings.confirmed.where(confirmed_at: activity.moved_at..) if change?)].compact.flat_map { |bookings| bookings.where.not(contact_id: nil).pluck(:contact_id) }
    Contact.hearing_of_patufets.where.not(id: told)
  end

  # Those of the term that are still to come and that everybody can see.
  def sessions = calendar? ? term.sessions.announced.not_cancelled.upcoming.includes(:live_editions, :rates, :venue, :current_address).to_a : [activity]

  def speaks_of?(activity) = calendar? ? facts_sent.key?(activity.id) : self.activity == activity
end
