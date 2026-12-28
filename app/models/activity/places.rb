# Who has a place in an activity, and what the form asks them. The number that can come is in places, with a
# limit for each age if the board wants one.
module Activity::Places
  extend ActiveSupport::Concern

  QUESTIONS = %w[allergies children language phone photos]
  WAYS_TO_PAY_LATER = %w[cash transfer]
  ONLINE = "online"
  REFUND_DAYS = 7.days
  LISTS = {asks: QUESTIONS, bands_without_place: Rate::AGE_BANDS, pay_later: WAYS_TO_PAY_LATER}

  included do
    has_many :bookings, inverse_of: :activity

    normalizes(*LISTS.keys, with: -> { it.compact_blank.uniq.sort })

    validates :most_adults, :most_minors, :most_infants, numericality: {only_integer: true, greater_than_or_equal_to: 0}, allow_nil: true
    LISTS.each { |name, values| validate -> { errors.add name, :inclusion if (self[name] - values).any? } }
    validate -> { errors.add :rates, :ordered, message: self.class.refusal(:ordered) }, if: :ordered_product_removed?

    normalizes :pay_until, :refund_until, with: -> { it.change(sec: 0) }
    validates :pay_until, :refund_until, comparison: {less_than_or_equal_to: :starts_at, message: refusal(:after_starting)}, allow_nil: true, if: :starts_at

    before_destroy :stay_with_bookings, prepend: true
    after_save -> { bookings.unconfirmed.find_each(&:end_with_activity) }, if: -> { saved_change_to_cancelled_at? && cancelled? }
    # As stored: a form can save an activity that somebody else changed after it was read.
    after_save -> { as_stored.bookings.offered_a_place.find_each(&:move_end_of_offer) }, if: -> { saved_change_to_sign_up_closes_at? || saved_change_to_starts_at? }
    after_save -> { as_stored.follow_bookings }
  end

  def asks?(question) = asks.include?(question.to_s)

  # Those with a price, or all of them when the activity has none. A limit of 0 leaves an age out.
  def bands_on_offer
    priced = rates.any? ? rates.map(&:category) : Rate::AGE_BANDS
    (Rate::AGE_BANDS & priced).reject { most_of(it) == 0 }
  end

  def most_of(band) = public_send(:"most_#{band}s")

  # Until then whoever cancels gets everything back without asking.
  def refund_ends_at = refund_until || starts_at - REFUND_DAYS
  def pay_ends_at = pay_until || refund_ends_at

  def pays_online? = Payment.kinds_on.any?
  def ways_on_offer = [*(ONLINE if pays_online?), *ways_to_pay_later]
  # The board can withdraw the account while somebody is about to confirm.
  def ways_to_pay_later = pay_later.select { it != "transfer" || LegalText.published?(:bank_account) }

  def priced? = rates.any? { it.price.positive? }

  def price_of(band) = rates.any? ? rates.find { it.category == band }.price : 0

  # After every change of a booking or of the activity, in the same transaction: the free places go to those who
  # wait for them, as long as they can answer, and the page says whether there are any left. It is purged only when
  # that changes.
  def follow_bookings
    offer_free_places if Booking.open_for?(self)
    note_availability
    finish_unpaid_places
  end

  def note_availability
    return unless takes_sign_ups?

    now = Activity::Capacity.of(self).availability
    tell_when_full now
    return if now == availability

    update_columns availability: now
    EdgePurge.ask purge_tags
  end

  private

  # Once, when every place is somebody's for good: one that is held or offered can still come back.
  def tell_when_full(now)
    return update_columns(told_full_at: nil) if told_full_at && now != "none"
    return if told_full_at || now != "none" || cancelled? || bookings.unconfirmed.any? || bookings.confirmed.none?

    update_columns told_full_at: Time.current
    board_notices.create! kind: "sold_out" unless EdgeTags.importing
  end

  def as_stored = self.class.uncached { self.class.find(id) }

  def offer_free_places
    capacity = Activity::Capacity.of(self)
    self.class.uncached { bookings.in_line.includes(:attendees, :products).load }.each do
      next unless capacity.fits?(it, without_products: it.numbers[:places].any?)

      it.offer capacity
      capacity = Activity::Capacity.of(self)
    end
  end

  # Also when it would become the price of an age.
  def ordered_product_removed?
    removed = rates.select { it.marked_for_destruction? || (it.persisted? && it.category_changed?) }
    removed.any? && Booking::Product.exists?(rate: removed)
  end

  def stay_with_bookings
    return if bookings.none?

    errors.add :base, :booked, message: self.class.refusal(:booked)
    throw :abort
  end
end
