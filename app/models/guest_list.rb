# Those who have a place in an activity, read once for the page, the file and the notices.
class GuestList
  attr_reader :activity

  def initialize(activity)
    @activity = activity
  end

  # By name. The names are encrypted, so the database cannot sort them.
  def bookings
    @_bookings ||= activity.bookings.confirmed.includes(:added_by, :contact, attendees: :ticket_code, products: :rate, payments: :refunds)
      .sort_by { [Contact.fold(it.name), it.id] }
  end

  def people = bookings.flat_map { people_of it }
  def people_of(booking) = booking.pieces.grep(Attendee)
  def products_of(booking) = booking.pieces.grep(Booking::Product)

  # In the order of the ages, without those of which nobody comes.
  def by_band = people.map(&:category).tally.sort_by { |band, _| Rate::AGE_BANDS.index(band) }.to_h

  def unpaid = bookings.select(&:unpaid?)
  def in_line = @_in_line ||= activity.bookings.in_line.includes(:attendees, products: :rate).to_a
  def answering = activity.bookings.unconfirmed.count

  # The answer of the form can be older than a refusal, or somebody else can have signed them up.
  def no_photos?(attendee) = attendee.photos_allowed == false || refusals.any? { named?(it, attendee) }

  # Those who refused with the address or the contact of a booking, and are none of its people by their name.
  def others_without_photos(booking)
    refusals.select { it.of? contact_ids: [booking.contact_id].compact, email_addresses: [booking.email_address].compact }
      .reject { |refusal| people_of(booking).any? { named?(refusal, it) } }.map(&:name).uniq
  end

  private

  def named?(refusal, attendee) = attendee.name.present? && Contact.fold(refusal.name) == Contact.fold(attendee.name)

  def refusals = @_refusals ||= PhotoRefusal.standing.to_a
end
