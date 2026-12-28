# A booking that a member writes down for somebody, and what a member decides about one. The person has accepted nothing
# in a form, so it has no consent, and nobody writes here that they accept photos: only that they do not.
module Booking::ByHand
  extend ActiveSupport::Concern

  FREE = "free"
  LATER = "later_"

  # Only members read these.
  def self.refusal(reason) = I18n.t(reason, scope: "gestio.guests.refusals", locale: :ca)

  included do
    belongs_to :added_by, class_name: "Member", optional: true
  end

  class_methods do
    # A way to pay is money that has come, and with later_ before it, money that will.
    def ways_by_hand(activity) = activity.priced? ? [*Payment::BY_HAND, *activity.ways_to_pay_later.map { "#{LATER}#{it}" }, FREE] : [FREE]
  end

  # It never takes more places than there are. While the sign-up is open those who wait come first. Afterwards nobody in
  # the list is offered a place any more, and the member decides. Without an address the person gets no mail. seen is
  # the full price that the member had read.
  def put_on_list(way:, by:, seen:, received_at: nil)
    change do
      next refuse_by_hand(:added_already) if persisted? || (browser && activity.bookings.exists?(browser:))
      next refuse_by_hand(:no_list) if activity.cancelled? || !activity.takes_sign_ups?
      next false unless valid?(:by_hand)
      next refuse(:not_on_offer) unless on_offer?
      next refuse(:other_total) unless seen.to_i == price_now
      next refuse(:way_to_pay) unless way.in?(self.class.ways_by_hand(activity))

      activity.follow_bookings
      next refuse_by_hand(:no_places) unless capacity(without: nil).fits?(self)

      charge
      forgive if way == FREE
      money = new_money(way:, received_at:, by:) if way.in?(Payment::BY_HAND) && !free?
      next false if money && !valid_money?(money)

      attendees.each do |person|
        person.photos_allowed = nil if person.photos_allowed
        person.keep_what_is_asked
      end
      self.added_by = by
      self.contact = contact_by_hand
      update! state: "confirmed"
      money&.save!
      # A card at the event is for whoever pays there.
      way_to_pay = way.delete_prefix(LATER).presence_in(Activity::Places::WAYS_TO_PAY_LATER) || "cash" unless free?
      confirm_with way_to_pay, payment: (money if money && order_details_due?(money))
    end
  end

  # For somebody who signed up and does not have to pay after all.
  def make_free(seen:)
    change do
      next refuse(:changed_meanwhile) unless unpaid? && seen.to_i == total

      forgive
      pieces.each(&:save!)
      update! way_to_pay: nil
      messages.create! kind: "change"
    end
  end

  private

  def forgive = pieces.each { it.amount = 0 }

  def valid_money?(money) = money.valid? || (errors.merge!(money.errors) && false)

  def contact_by_hand
    details = {name:, phone:, language:, test_data: activity.test_data}
    return Contact.create!(**details) unless email_address

    Contact.for(email_address, **details).tap { it.keep_for_good if it.test_data && !test_data }
  end

  def refuse_by_hand(reason)
    errors.add :base, reason, message: Booking::ByHand.refusal(reason)
    false
  end
end
