# How many can still come to an activity. It counts when it is made, so make a new one after each change, and
# inside the transaction that takes the places.
class Activity::Capacity
  # A fifth of the places, and never more than this.
  FEW = 10

  class << self
    # Without the places of one booking, for another that comes instead of it.
    def of(activity, without: nil)
      ApplicationRecord.uncached do
        people, products = [Attendee, Booking::Product].map { it.taking_places_in(activity).where.not(booking: without) }
        new activity, people: people.group(:category).count, products: products.group(:rate_id).count
      end
    end

    # As if nobody had signed up.
    def whole(activity) = new(activity, people: {}, products: {})
  end

  def initialize(activity, people:, products:)
    @activity = activity
    @people = people
    @products = products
  end

  def fits?(booking)
    people = booking.attendees.reject(&:cancelled_at).map(&:category).tally
    products = booking.products.reject(&:cancelled_at).map(&:rate_id).tally

    people.all? { |band, number| @activity.bands_on_offer.include?(band) && enough?(left_of(band), number) } &&
      enough?(places_left, people.slice(*bands_with_place).values.sum) &&
      products.all? { |id, number| enough?(stock_left(id), number) }
  end

  # Nil without a limit.
  def places_left = left(@activity.places, @people.slice(*bands_with_place).values.sum)

  def left_of(band) = left(@activity.most_of(band), @people.fetch(band, 0))

  def stock_left(rate_id) = left(@activity.rates.find { it.id == rate_id }.stock, @products.fetch(rate_id, 0))

  # What the public page says, which shows no number.
  def availability
    left = left_to_book
    if left.nil? then "places"
    elsif left.zero? then "none"
    elsif left <= [self.class.whole(@activity).left_to_book.fdiv(5).ceil, FEW].min then "few"
    else "places"
    end
  end

  # An activity can also sell only products.
  def left_to_book = @activity.bands_on_offer.any? ? people_left : products_left

  private

  def people_left
    counted = @activity.bands_on_offer & bands_with_place
    limits = (counted.presence || @activity.bands_on_offer).map { left_of it }
    [sum(limits), (places_left if counted.any?)].compact.min
  end

  def products_left = sum(@activity.rates.select(&:product?).map { stock_left it.id })

  # Nil when one of them has no limit.
  def sum(limits) = (limits.sum if limits.none?(&:nil?))

  def bands_with_place = Rate::AGE_BANDS - @activity.bands_without_place

  # The board can lower a limit below those who come already.
  def left(limit, taken) = limit && [limit - taken, 0].max

  # Nobody new needs no place, also when more came than there are.
  def enough?(left, number) = left.nil? || number <= left
end
