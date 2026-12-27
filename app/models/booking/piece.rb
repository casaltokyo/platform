# A person or a product of a booking. Its amount is what was asked for it, so what goes back later never
# depends on the price of that day. One that is taken out stays, with its amount.
module Booking::Piece
  extend ActiveSupport::Concern

  included do
    before_validation -> { self.test_data = booking.test_data }, on: :create

    scope :taking_places_in, ->(activity) { where(cancelled_at: nil).joins(:booking).merge(Booking.taking_places.where(activity:)) }
  end
end
