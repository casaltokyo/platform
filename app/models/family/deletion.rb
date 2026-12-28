# What a family deletes by itself: children, the account of the adult who is signed in with everything that is about
# them, and photos of the activities where they were. The other adults keep their accounts.
#
#   deletion = Family::Deletion.new(Current.identity, children: ids, account: true, photos: ids)
#   deletion.carry_out
#
# carry_out says whether it was done, and otherwise refusal says why nothing was.
class Family::Deletion
  # A sign-up that is given up, or some of its people. returned is what goes back by itself, asked what a member has to
  # decide, and kept what was paid and does not go back, because the date has passed.
  Coming = Data.define(:booking, :gone, :returned, :asked, :kept) do
    def initialize(returned: 0, asked: 0, kept: 0, **) = super
  end

  # They go for everybody, and for good, so whoever wants more of them away writes to the board.
  MOST_PHOTOS = 10

  Refused = Class.new(StandardError)

  attr_reader :contact, :refusal

  def initialize(identity, children: nil, account: true, photos: [])
    @identity = identity
    @contact = identity.contact
    @account = account
    @chosen = children
    # Only with the account, so that it happens once.
    @photo_ids = account ? photos : []
  end

  def account? = @account

  # False while the name and the address wait for something that is still open.
  def at_once? = !!@at_once

  def saved_children = contact ? contact.children.oldest_first : []

  # Without any adult nobody would be left to look after them.
  def children = (@chosen.nil? || (account? && contact&.last_of_family?)) ? saved_children : saved_children.select { it.id.in? @chosen }

  def nothing_chosen? = !account? && children.empty?

  def too_many_photos? = @photo_ids.uniq.size > MOST_PHOTOS

  def other_adults? = contact&.family.present? && !contact.last_of_family?

  def coming
    pending_bookings.filter_map do |booking|
      gone = what_goes_of(booking)
      next if gone.empty?

      amount = booking.paid_for(gone)
      Coming.new(booking:, gone:, **(amount.positive? ? {booking.money_of_given_up(staying: booking.pieces - gone) => amount} : {}))
    end
  end

  # What keeps the name and the address here for some time, without the sign-ups that are given up now.
  def unfinished
    return [] unless contact

    # An activity that was called off can be taken up again, so its sign-ups stay.
    others = contact.bookings.pending.where.not(id: pending_bookings)
    reasons = contact.unfinished.reject { it == :booked && pending_bookings.any? && others.none? }
    reasons |= %i[transfer_to_come] if coming.any? { it.booking.contact_id == contact.id && it.booking.unpaid? && it.booking.way_to_pay == "transfer" }
    reasons
  end

  # The photos that visitors see of the activities where somebody of the family was.
  def galleries
    return [] if contact.nil? || contact.asked_to_leave_at

    came = Booking.confirmed.where(contact: contact.household).select(:activity_id)
    Album.published.where(activity: Activity.where(id: came)).includes(activity: :live_editions)
      .map { [it.activity, it.shown_photos.to_a] }.reject { |_, photos| photos.empty? }
  end

  def carry_out
    Contact.transaction do
      remove_photos
      coming.each { give_up it }
      children.each { it.destroy || refuse(it) }
      @at_once = leave if account?
      true
    end
  rescue Refused => error
    @refusal = error.message
    false
  end

  private

  def pending_bookings
    return [] unless contact

    Booking.pending.merge(Activity.not_cancelled).where(contact: contact.household).includes(:products, :hold, attendees: :child, payments: :refunds, activity: :live_editions).sort_by { it.activity.starts_at }
  end

  def what_goes_of(booking)
    return booking.pieces if account? && booking.contact_id == contact.id

    people = booking.pieces.grep(Attendee)
    chosen = children.map(&:id)
    gone = people.select { it.child_id.in? chosen }
    # Products do not stay without anybody who comes for them.
    (gone.any? && gone.size == people.size) ? booking.pieces : gone
  end

  def give_up(coming)
    booking = coming.booking
    done = (coming.gone.size == booking.pieces.size) ? booking.cancel : booking.take_out(*coming.gone)
    done || refuse(booking)
  end

  # One can go with another that is the same picture.
  def remove_photos
    return if @photo_ids.empty?

    galleries.flat_map(&:last).select { it.id.in? @photo_ids }.each { |photo| PhotoRemoval.carry_out(photo, by: nil) if Photo.exists?(photo.id) }
  end

  def leave
    # Somebody of whom there is only an address gets a contact for a moment, so that all that is about them is looked
    # for in one way.
    person = contact || Contact.for(@identity.email_address, test_data: @identity.test_data)
    Conversation.forget person
    person.contact_messages.destroy_all
    person.leave_newsletter because: :asked
    person.identities.each(&:shut_out)
    person.reload.leave
  end

  def refuse(record) = raise(Refused, record.errors.full_messages.to_sentence)
end
