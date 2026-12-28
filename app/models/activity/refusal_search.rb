# Who does not want to appear in a photo or a video that an activity uses. A child without an answer counts as one
# who does not. It reads each thing once, so that the photos of a gallery are asked about together.
class Activity::RefusalSearch
  # record is the refusal, the attendee or the child that says so. Its name is read only when a page shows it,
  # because whoever reads that of a child is written down.
  Person = Data.define(:record, :reason) do
    def key = "#{record.class.name}/#{record.id}"
    def name = record.name
    # Who booked for somebody without a name.
    def booked_by = record.booking.name
  end

  def initialize(activity)
    @activity = activity
  end

  # Only its own bookings say who can be in a photo of the activity. A poster, or a photo of another year, can show
  # anybody, and so can a photo of an activity without bookings, or a video without a date.
  def since(uploaded_at)
    return @_here_alone ||= here.uniq(&:key) if of_it?(uploaded_at) && came.any?

    before = elsewhere.select { it.activity.starts_at <= (uploaded_at || Time.current) }
    # A later photo has the same bookings before it, or more.
    (@_anywhere ||= {})[before.size] ||= (here + anywhere(before)).uniq(&:key)
  end

  private

  # No photo says where it was taken, but one that was uploaded before the activity began is of something else.
  def of_it?(uploaded_at) = uploaded_at && !@activity.starts_at.nil? && uploaded_at >= @activity.starts_at

  def standing = @_standing ||= PhotoRefusal.standing.newest_first.to_a
  def came = @_came ||= @activity.bookings.confirmed.includes(attendees: :child, contact: [:identities, family: [:children, contacts: :identities]]).to_a
  def here = @_here ||= came.flat_map { refusals_in it }

  def anywhere(before)
    standing.map { Person.new(it, :refused) } + children.map { Person.new(it, :child) } +
      before.flat_map { without_permission(attendees_of(it), it.contact&.family&.children.to_a) }
  end

  def children = @_children ||= Child.where(photos_allowed: [nil, false]).order(:id).to_a

  # Of a booking whose person is not here any more nobody knows who to look for.
  def elsewhere
    @_elsewhere ||= Booking.confirmed.joins(:activity).where.not(activity: @activity).where.not(activities: {starts_at: nil})
      .where.not(name: nil).where(id: Attendee.where(photos_allowed: [nil, false]).select(:booking_id)).includes(:activity, attendees: :child, contact: {family: :children}).to_a
  end

  def attendees_of(booking) = booking.attendees.reject(&:cancelled_at)

  def refusals_in(booking)
    attendees = attendees_of(booking)
    family = booking.contact&.family
    children = family&.children.to_a

    standing.select { of_adults?(it, booking, family) || could_be_among?(it, attendees) }.map { Person.new(it, :refused) } +
      (forgotten_child?(booking, attendees) ? self.children : children.reject(&:photos_allowed?)).map { Person.new(it, :child) } +
      without_permission(attendees, children)
  end

  # The same as Contact#all_photo_refusals, for many at once.
  def of_adults?(refusal, booking, family)
    adults = [booking.contact, *family&.contacts].compact
    refusal.of? contact_ids: adults.map(&:id), email_addresses: [booking.email_address, *adults.flat_map { it.identities.map(&:email_address) }]
  end

  # Somebody who came with the booking of another person. An activity that does not ask for the names keeps none, and
  # then it can be anybody.
  def could_be_among?(refusal, attendees) = attendees.any? { it[:name].blank? || refusal.names?(it[:name]) }

  # Nobody knows any more which child came, and any of them can have said no since.
  def forgotten_child?(booking, attendees) = booking.name.nil? && attendees.any?(&:child?)

  # A booking can have the first name alone. Read with name, it would write down that a member opened the child, or downloaded
  # its data when the answer is a picture, and nobody gets to see the name here.
  def named_as?(attendee, child)
    words, all = [attendee[:name], child[:name]].map { Contact.fold(it).split }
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
