# One unit of something that is sold with an activity.
class Booking::Product < ApplicationRecord
  include Sensitive
  include Booking::Piece

  belongs_to :booking, inverse_of: :products
  belongs_to :rate, -> { product }

  def price = booking.activity.rates.find(rate_id).price
end
