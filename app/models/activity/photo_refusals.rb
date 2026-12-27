# Who does not want to appear in a photo that an activity uses. A child without an answer counts as one who does
# not.
module Activity::PhotoRefusals
  # record is the refusal, the attendee or the child that says so. Its name is read only when a page shows it,
  # because whoever reads that of a child is written down.
  Person = Data.define(:record, :reason) do
    def key = "#{record.class.name}/#{record.id}"
    def name = record.name
  end

  WHO_CAME = [:attendees, contact: {family: %i[children contacts]}]

  # Only its own bookings say who can be in a photo of the activity. A poster, or a photo of another year, can show
  # anybody, and so can a photo of an activity without bookings.
  def photo_refusals(photo)
    came = bookings.confirmed.includes(WHO_CAME).to_a
    here = came.flat_map { refusals_in it }

    ((photo_of_it?(photo) && came.any?) ? here : here + refusals_anywhere(photo)).uniq(&:key)
  end

  private

  # No photo says where it was taken, but one that was uploaded before the activity began is of something else.
  def photo_of_it?(photo) = !starts_at.nil? && photo.created_at >= starts_at

  def refusals_anywhere(photo)
    before = Booking.confirmed.joins(:activity).where.not(activity: self).where(activities: {starts_at: ..photo.created_at}).includes(WHO_CAME)

    PhotoRefusal.standing.newest_first.map { Person.new(it, :refused) } +
      Child.where(photos_allowed: [nil, false]).order(:id).map { Person.new(it, :child) } +
      before.flat_map { without_permission(attendees_of(it), it.contact&.family&.children.to_a) }
  end

  def attendees_of(booking) = booking.attendees.reject(&:cancelled_at)

  def refusals_in(booking)
    attendees = attendees_of(booking)
    family = booking.contact&.family
    children = family&.children.to_a
    adults = [booking.contact, *family&.contacts].compact.uniq

    refused = adults.flat_map { it.all_photo_refusals.standing.to_a }
    refused += PhotoRefusal.standing.where(contact: nil, email_address: booking.email_address) if booking.email_address
    refused += refused_by_name(attendees)

    refused.map { Person.new(it, :refused) } +
      children.reject(&:photos_allowed?).map { Person.new(it, :child) } +
      without_permission(attendees, children)
  end

  # Somebody who came with the booking of another person.
  def refused_by_name(attendees)
    names = attendees.filter_map { Contact.fold(it.name).presence }
    names.any? ? standing_photo_refusals.select { Contact.fold(it.name).in? names } : []
  end

  def standing_photo_refusals = @_standing_photo_refusals ||= PhotoRefusal.standing.to_a

  # Those of a family have answered already when they were registered.
  def without_permission(attendees, children)
    minors, adults = attendees.partition(&:child?)
    unanswered = minors.select { it.photos_allowed.nil? }
    unanswered = [] if children.any? && children.all?(&:photos_allowed?) && minors.size <= children.size

    adults.select { it.photos_allowed == false }.map { Person.new(it, :refused) } +
      (unanswered + minors.select { it.photos_allowed == false }).map { Person.new(it, :child) }
  end
end
