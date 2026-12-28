# A course is bought whole and has a minimum of pupils. Three days before it begins it goes ahead, or it is cancelled.
# One that is planned or announced later than that has no such day, and a member decides.
module Activity::Course
  extend ActiveSupport::Concern

  FEWEST = 2
  DECIDED_BEFORE = 3.days
  DECIDED_AT_THE_LATEST = 1.day

  included do
    has_one :course_decision, dependent: :destroy, inverse_of: :activity

    before_validation -> { self.fewest = kind.course? ? fewest || FEWEST : nil }
    before_validation -> { self.goes_ahead_at = nil unless kind.course? }
    validates :fewest, numericality: {only_integer: true, greater_than: 0}, allow_nil: true
    validates :fewest, comparison: {less_than_or_equal_to: :places, message: refusal(:more_than_places)}, if: -> { fewest && places }
    validate -> { errors.add :rates, :long_contract, message: LongContract.refusal }, if: :long_contract?

    after_save :plan_decision, if: -> { saved_change_to_starts_at? || saved_change_to_kind_name? }
  end

  def decided_at = starts_at - DECIDED_BEFORE

  def goes_ahead_state
    return unless fewest && !cancelled? && !finished?
    return :goes_ahead if goes_ahead_at

    :to_be_decided if details? && (course_decision&.pending? || course_decision&.in_progress?)
  end

  # Whoever needs no place comes with a pupil.
  def pupils = pupils_in(Attendee.taking_places_in(self).merge(Booking.confirmed))

  # Somebody who holds a place, or was offered one, can be the one who is missing.
  # A list can offer a place to one person after another, so there is an end to it.
  def waits_for_a_pupil? = to_decide? && DECIDED_AT_THE_LATEST.from_now.before?(starts_at) && pupils < fewest && pupils_in(Attendee.taking_places_in(self)) >= fewest

  def decide_whether_it_goes_ahead
    return unless to_decide?

    if pupils >= fewest
      update! goes_ahead_at: Time.current
      tell_about_course "goes_ahead"
    else
      now = Time.current
      # Before it is cancelled, which prepares a notice for those who were not told.
      tell_about_course "called_off"
      mark_cancelled by: nil, at: now
      # What the texts promised for this case. No member has to confirm it.
      Activity::RefundList.new(self).give_back_all by: nil
    end
  end

  # By its decision, and not by a member.
  def called_off? = cancelled? && cancelled_by_id.nil? && !!course_decision&.done?

  private

  def tell_about_course(outcome)
    bookings.confirmed.where.not(email_address: nil).find_each { it.messages.create! kind: outcome }
    board_notices.create! kind: "course_#{outcome}"
  end

  def to_decide? = !!fewest && details? && !cancelled? && !goes_ahead_at && starts_at.future?

  def pupils_in(attendees) = attendees.where.not(category: bands_without_place).count

  def long_contract?
    kind.course? && starts_at && ends_at && (dearest = kept_rates.reject(&:product?).filter_map(&:price).max) && LongContract.between?(starts_at.to_date, ends_at.to_date, price: dearest)
  end

  def plan_decision
    return if called_off?

    if !kind.course? || decided_at.past? then course_decision&.destroy!
    elsif course_decision then course_decision.update! state: "pending", attempts: 0, due_at: decided_at
    else create_course_decision! due_at: decided_at
    end
  end
end
