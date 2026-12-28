# Who does not want to appear in a photo that an activity uses. A child without an answer counts as one who does
# not.
module Activity::PhotoRefusals
  # record is the refusal, the attendee or the child that says so. Its name is read only when a page shows it,
  # because whoever reads that of a child is written down.
  Person = Data.define(:record, :reason) do
    def key = "#{record.class.name}/#{record.id}"
    def name = record.name
  end

  # Only its own bookings say who can be in a photo of the activity. A poster, or a photo of another year, can show
  # anybody, and so can a photo of an activity without bookings.
  def photo_refusals(photo)
    standing = PhotoRefusal.standing.newest_first.to_a
    came = bookings.confirmed.includes(:attendees, contact: [:identities, family: [:children, contacts: :identities]]).to_a
    here = came.flat_map { refusals_in it, standing }

    ((photo_of_it?(photo) && came.any?) ? here : here + refusals_anywhere(photo, standing)).uniq(&:key)
  end

  private

  # No photo says where it was taken, but one that was uploaded before the activity began is of something else.
  def photo_of_it?(photo) = !starts_at.nil? && photo.created_at >= starts_at

  def refusals_anywhere(photo, standing)
    before = Booking.confirmed.joins(:activity).where.not(activity: self).where(activities: {starts_at: ..photo.created_at})
      .where(id: Attendee.where(photos_allowed: [nil, false]).select(:booking_id)).includes(:attendees, contact: {family: :children})

    standing.map { Person.new(it, :refused) } +
      Child.where(photos_allowed: [nil, false]).order(:id).map { Person.new(it, :child) } +
      before.flat_map { without_permission(attendees_of(it), it.contact&.family&.children.to_a) }
  end

  def attendees_of(booking) = booking.attendees.reject(&:cancelled_at)

  def refusals_in(booking, standing)
    attendees = attendees_of(booking)
    family = booking.contact&.family
    children = family&.children.to_a

    standing.select { of_adults?(it, booking, family) || of_somebody_named?(it, attendees) }.map { Person.new(it, :refused) } +
      children.reject(&:photos_allowed?).map { Person.new(it, :child) } +
      without_permission(attendees, children)
  end

  # The same as Contact#all_photo_refusals, for many at once.
  def of_adults?(refusal, booking, family)
    adults = [booking.contact, *family&.contacts].compact
    refusal.of? contact_ids: adults.map(&:id), email_addresses: [booking.email_address, *adults.flat_map { it.identities.map(&:email_address) }]
  end

  # Somebody who came with the booking of another person.
  def of_somebody_named?(refusal, attendees)
    name = Contact.fold(refusal.name)
    name.present? && attendees.any? { Contact.fold(it.name) == name }
  end

  # A booking can have the first name alone. The name of the child is read past what writes it down, because nobody
  # gets to see it here.
  def named_as?(attendee, child)
    words, all = [attendee.name, child[:name]].map { Contact.fold(it).split }
    words.any? && (words - all).empty?
  end

  # A child of the family has answered already when it was registered, and a guest has not.
  def without_permission(attendees, children)
    minors, adults = attendees.partition(&:child?)
    allowed = children.select(&:photos_allowed?)
    unanswered = minors.select { |minor| minor.photos_allowed.nil? && allowed.none? { named_as?(minor, it) } }

    adults.select { it.photos_allowed == false }.map { Person.new(it, :refused) } +
      (unanswered + minors.select { it.photos_allowed == false }).map { Person.new(it, :child) }
  end
end
