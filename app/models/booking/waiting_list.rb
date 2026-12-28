# What a booking does when the activity is full. A place that becomes free is offered to the first in the list
# for whom it is enough, for a day at most, and never after the sign-up closes.
module Booking::WaitingList
  extend ActiveSupport::Concern

  OFFERED_FOR = 24.hours

  included do
    scope :offered_a_place, -> { unconfirmed.where.not(offer_ends_at: nil) }
    scope :in_line, -> { waiting.order(:waiting_since, :id) }
  end

  class_methods do
    # What kept the free places from being offered, such as a text or a way to pay that was missing, is here now.
    def offer_what_is_free = Activity.where(id: waiting.select(:activity_id)).find_each { it.lock!.follow_bookings }
  end

  # Offered at once when there is place for it after all.
  def wait
    answered_change do
      next refuse(:waiting_already) if browser && Booking.waiting.or(Booking.offered_a_place).exists?(activity:, browser:, email_address:)

      begun = begun_before
      next false unless use_code(without: begun)

      begun&.make_way
      keep_contact
      update! state: "waiting", waiting_since: Time.current
      messages.create! kind: "waiting"
    end
  end

  # Called with the activity locked, by Activity#follow_bookings.
  def offer(capacity)
    leave_out_sold_out capacity
    update! offer_ends_at: OFFERED_FOR.from_now
    offer_until_its_end
    messages.create! kind: "offer"
  end

  # The person has the time of the last screen, and never more than what is left of the offer. The same click
  # twice is not refused.
  def accept
    change do
      next true if confirmed? || (holding? && offer_ends_at)
      next refuse(:offer_ended) unless state.in?(self.class::UNCONFIRMED) && offer_open?
      next refuse(:not_on_offer) unless on_offer?
      next refuse(obstacle) if obstacle
      # The amount that is being paid cannot change.
      next refuse(:payment_ending) if payments.under_way.any?

      charge
      update! state: "held"
      keep_places_until [self.class::HELD_FOR.from_now, offer_end].min
    end
  end

  def offer_open? = offer_ends_at.present? && offer_end.future? && activity.sign_up_state == :open

  def offer_end = [offer_ends_at, activity.sign_up_ends_at].min

  # The board moved the closing of the sign-up. Whoever has accepted gets no more time than before.
  def move_end_of_offer
    offered? ? offer_until_its_end : keep_places_until([hold.ends_at, offer_end].min)
  end

  # Whoever waits for a place gets it also when the product has gone meanwhile. The page and the mail say so.
  def leave_out_sold_out(capacity)
    pieces.grep(Booking::Product).group_by(&:rate_id).each do |rate_id, units|
      units.drop(capacity.stock_left(rate_id) || units.size).each { it.update! cancelled_at: Time.current }
    end
  end

  def offer_until_its_end
    update! state: "offered"
    keep_places_until offer_end
  end
end
