# How somebody leaves the contacts: because they or the board want it, or because nothing was heard of them for years.
# What the Casal has to keep stays without the contact: a payment with who made it, a refusal of photos, and that a
# newsletter was asked for.
module Contact::Leaving
  extend ActiveSupport::Concern

  included do
    before_destroy -> { Conversation.forget self }, prepend: true
    before_destroy :leave_behind, prepend: true
    before_destroy :stay_with_pending_bookings, prepend: true
    before_destroy :stay_while_owed_money, prepend: true
    before_destroy :stay_with_lessons_left, prepend: true
    after_destroy :leave_addresses_and_family
  end

  class_methods do
    # Nobody of the board, and nobody whose children are here: those stay until the family wants to delete them.
    def inactive_since(time)
      where(created_at: ..time).where.not(id: Identity.where(id: Member.current.select(:identity_id)).where.not(contact_id: nil).select(:contact_id))
        .where("contacts.family_id IS NULL OR contacts.family_id NOT IN (?)", Child.select(:family_id)).reject { it.heard_of_since?(time) || it.unfinished.any? }
    end

    # Those who deleted themselves while something was still open. Whoever came back meanwhile stays.
    def let_go_of_those_who_asked
      where.not(asked_to_leave_at: nil).find_each.count do |contact|
        next contact.update!(asked_to_leave_at: nil) && false if contact.heard_of_since?(contact.asked_to_leave_at, only_begun: true)

        # What they wrote meanwhile, such as the answer to a mail about their money, is read before it goes.
        contact.unfinished.empty? && Conversation.of(contact).waiting.none? && contact.destroy
      end
    end
  end

  # What cannot be done any more once nobody knows who the person is.
  def unfinished
    reasons = {
      booked: -> { booked? || children_booked? },
      lessons_left: -> { lessons_left? },
      money_owed: -> { money_owed? },
      money_to_return: -> { money_to_return? },
      transfer_to_come: -> { bookings.given_up_unpaid.where(way_to_pay: "transfer").any? },
      mail_to_send: -> { mail_to_send? }
    }
    reasons.select { |_, open| open.call }.keys
  end

  # At once, or when nothing is unfinished any more. Says whether it was at once.
  def leave
    return true if unfinished.empty? && destroy

    update! asked_to_leave_at: Time.current
    false
  end

  # only_begun leaves out what was here before and goes on, and messages: our mail about a refund asks for an answer.
  def heard_of_since?(time, only_begun: false)
    since = (time..)
    begun = [bookings, donations, lesson_packs, taught_packs, subscriptions.current, (family.children if last_of_family?)].compact.any? { it.where(created_at: since).any? }
    return begun if begun || only_begun

    bookings.joins(:activity).merge(Activity.where(ends_at: since).or(Activity.where(ends_at: nil))).any? || subscriptions.current.any? || Conversation.of(self).any? ||
      [*lesson_packs, *taught_packs].any? { it.expires_on >= time.to_date } || past_sales.where(sold_at: since).any? ||
      payments.where(received_at: since).any? || reimbursements.pending.or(reimbursements.where(paid_on: time.to_date..)).any? || links_to_tasks.usable.any?
  end

  def payments
    [bookings, donations, lesson_packs, past_sales].map { Payment.where(payable_type: it.klass.polymorphic_name, payable_id: it.select(:id)) }.reduce(:or)
  end

  private

  def booked? = bookings.pending.any?

  def lessons_left? = [*lesson_packs.going_on, *taught_packs.going_on].any? { it.left.positive? }

  # Another adult can have signed them up, and be gone.
  def children_booked? = last_of_family? && family.children_booked?

  def money_owed? = reimbursements.pending.any?

  def money_to_return?
    payments.under_way.any? || Refund.unsettled.where(payment: payments).any? || RefundRequest.waiting.where(booking: bookings).any? ||
      bookings.confirmed.includes(:activity).any?(&:owed_after_cancelling?)
  end

  def mail_to_send?
    {Booking::Message => {booking: bookings}, Donation::Message => {donation: donations}, LessonPack::Message => {lesson_pack: lesson_packs}}.any? { |model, whose| model.where(state: %w[pending in_progress], **whose).any? }
  end

  # Somebody who still has to come would be on the list without a name or an address.
  def stay_with_pending_bookings
    refuse_to_leave :booked if booked?
    refuse_to_leave :children_booked if children_booked?
  end

  def stay_with_lessons_left
    refuse_to_leave :lessons_left if lessons_left?
  end

  def stay_while_owed_money
    refuse_to_leave :money_owed if money_owed?
  end

  def refuse_to_leave(reason)
    errors.add :base, reason, message: I18n.t(reason, scope: "gestio.contacts", locale: :ca)
    throw :abort
  end

  def leave_behind
    [*bookings, *donations, *lesson_packs, *past_sales].each(&:forget_person)
    subscriptions.each(&:outlive_contact)
    [subscriptions, consents].each(&:reset)
    @_addresses = identities.to_a
    SubscriptionRequest.where(email_address: @_addresses.map(&:email_address)).delete_all
    access_records.update_all person: nil
    standing = all_photo_refusals.to_a.each { it.outlive self }.select(&:standing?)
    # The person can come back with any of the addresses.
    (@_addresses.map(&:email_address) - standing.map(&:email_address)).each { standing.first&.copy email_address: it }
  end

  def leave_addresses_and_family
    @_addresses.each(&:leave_contact)
    family.destroy! if last_of_family?
  end
end
