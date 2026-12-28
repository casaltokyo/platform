# The saved children that somebody who is signed in picks for a session. What the Casal knows of each one is not asked
# again.
module Booking::SavedChildren
  extend ActiveSupport::Concern

  included do
    # Who is signed in while the form is filled in.
    attr_accessor :asked_by
  end

  class_methods do
    # The sessions that this person or another adult of the family signed up for.
    def of_family(contact) = where(contact: contact.family&.contacts || contact).joins(:activity).merge(Activity.of_terms)
  end

  def picks_children? = activity.for_families? && asked_by.present?

  def picks = activity.picks(asked_by.contact ? asked_by.contact.children.oldest_first : [], without: begun_before)

  def bring(children)
    children.select(&:birth_date).each { attendees.build.stand_for it }
  end

  # The link of a booking opens it for whoever has it. The adult who made it can have left the family since.
  def shows_link_to?(booking) = asked_by.contact.present? && self.class.of_family(asked_by.contact).exists?(booking.id)

  def children_ids = pieces.grep(Attendee).filter_map(&:child_id)

  # What the first step of the form chose, as it sends it.
  def choices
    guests = pieces.grep(Attendee).reject(&:child_id)
    {places: guests.map(&:category).tally, products: numbers[:products], children: children_ids}
  end

  # Nobody can finish it any more, and nothing has given its places back yet.
  def left_behind? = state.in?(self.class::UNCONFIRMED) && ended.present? && !paying?

  private

  # Asked inside the transaction, so two parents who press at once do not both get it.
  def child_signed_up?(without:) = activity.attendees_of_children(children_ids, without:).any?
end
