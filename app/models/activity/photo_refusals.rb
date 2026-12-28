# Who does not want to appear in a photo that an activity uses. A child without an answer counts as one who does
# not.
module Activity::PhotoRefusals
  # record is the refusal, the attendee or the child that says so. Its name is read only when a page shows it,
  # because whoever reads that of a child is written down.
  Person = Data.define(:record, :reason) do
    def key = "#{record.class.name}/#{record.id}"
    def name = record.name
    # Who booked for somebody without a name.
    def booked_by = record.booking.name
  end

  # Only its own bookings say who can be in a photo of the activity. A poster, or a photo of another year, can show
  # anybody, and so can a photo of an activity without bookings.
  def photo_refusals(photo)
    standing = PhotoRefusal.standing.newest_first.to_a
    came = bookings.confirmed.includes(attendees: :child, contact: [:identities, family: [:children, contacts: :identities]]).to_a
    here = came.flat_map { refusals_in it, standing }

    ((photo_of_it?(photo) && came.any?) ? here : here + refusals_anywhere(photo, standing)).uniq(&:key)
  end

  private

  # No photo says where it was taken, but one that was uploaded before the activity began is of something else.
  def photo_of_it?(photo) = !starts_at.nil? && photo.created_at >= starts_at

  def refusals_anywhere(photo, standing)
    before = Booking.confirmed.joins(:activity).where.not(activity: self).where(activities: {starts_at: ..photo.created_at})
      .where(id: Attendee.where(photos_allowed: [nil, false]).select(:booking_id)).includes(attendees: :child, contact: {family: :children})

    standing.map { Person.new(it, :refused) } +
      Child.where(photos_allowed: [nil, false]).order(:id).map { Person.new(it, :child) } +
      before.flat_map { without_permission(attendees_of(it), it.contact&.family&.children.to_a) }
  end

  def attendees_of(booking) = booking.attendees.reject(&:cancelled_at)

  def refusals_in(booking, standing)
    attendees = attendees_of(booking)
    family = booking.contact&.family
    children = family&.children.to_a

    standing.select { of_adults?(it, booking, family) || could_be_among?(it, attendees) }.map { Person.new(it, :refused) } +
      children.reject(&:photos_allowed?).map { Person.new(it, :child) } +
      without_permission(attendees, children)
  end

  # The same as Contact#all_photo_refusals, for many at once.
  def of_adults?(refusal, booking, family)
    adults = [booking.contact, *family&.contacts].compact
    refusal.of? contact_ids: adults.map(&:id), email_addresses: [booking.email_address, *adults.flat_map { it.identities.map(&:email_address) }]
  end

  # Somebody who came with the booking of another person. An activity that does not ask for the names keeps none, and
  # then it can be anybody.
  def could_be_among?(refusal, attendees)
    name = Contact.fold(refusal.name)
    attendees.any? { it.name.blank? || Contact.fold(it.name) == name }
  end

  # A booking can have the first name alone. child.name would write down that a member opened the child, or downloaded
  # its data when the answer is a picture, and nobody gets to see the name here.
  def named_as?(attendee, child)
    words, all = [attendee.name, child[:name]].map { Contact.fold(it).split }
    words.any? && all.first(words.size) == words
  end

  # A child of the family has answered already when it was registered, and a guest has not.
  def without_permission(attendees, children)
    saved, guests = attendees.partition(&:child)
    minors, adults = guests.partition(&:child?)
    registered = saved.map(&:child)
    allowed = children.select(&:photos_allowed?) - registered
    # Each child answers for one of them.
    unanswered = minors.select { it.photos_allowed.nil? }.reject { |minor| allowed.index { named_as?(minor, it) }&.then { allowed.delete_at it } }

    adults.select { it.photos_allowed == false }.map { Person.new(it, :refused) } +
      (registered.reject(&:photos_allowed?) + unanswered + minors.select { it.photos_allowed == false }).map { Person.new(it, :child) }
  end
end
