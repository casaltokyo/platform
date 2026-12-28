# What somebody who is signed in sees of their family: the children, and the sessions that any adult of it signed up for.
class Open::FamiliesController < Open::BaseController
  signed_in_only

  def show
    contact = Current.identity.contact
    @children = contact&.family ? contact.family.children.oldest_first : []
    bookings = contact ? Booking.of_family(contact).where.not(state: "lapsed").includes(:attendees, :hold, activity: %i[live_editions current_address]).sort_by { it.activity.starts_at } : []
    past, @coming = bookings.partition { it.activity.finished? }
    @past = past.reject(&:cancelled?).reverse
  end
end
