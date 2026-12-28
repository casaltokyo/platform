# Until when the places of a booking stay taken without being confirmed. That is ends_at: due_at moves on when
# giving them back fails, and must not give anybody more time.
class Booking::Hold < ApplicationRecord
  include Claimable

  belongs_to :booking, inverse_of: :hold

  def over? = !ends_at.future?

  private

  # The end comes first: an offer that goes on puts another hold in the place of this one. When the person
  # confirmed meanwhile this row is gone, and nothing happens. A payment under way ends first, and releases the
  # places then.
  def work_and_finish
    transaction do
      finish!
      booking.time_is_up
    end
  end
end
