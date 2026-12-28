require "test_helper"
require "support/inbound_mails"
require "support/patufets"
require "support/paying"
require "support/sample_conversations"
require "support/sample_lesson_packs"

class Family::DeletionTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Patufets
  include SampleConversations
  include SampleLessonPacks

  setup do
    two_weeks_before_the_session
    @merce, @jordi = contacts(:merce, :jordi)
  end

  test "a family without anything open is gone at once, and what it paid, refused and asked for stays" do
    booking = session_confirmed(@pau)
    pay_in_cash booking
    look_for_unfinished_work
    travel_to @session.ends_at + 1.day
    Current.reset
    conversation
    @merce.photo_refusals.create! name: "Mercè Prova", source: "photo_page", email_address: "merce@example.com"
    @merce.subscriptions.create! subject: "general", source: "site"
    identities(:merce).passkeys.create! webauthn_id: "1", public_key: "1", sign_count: 0
    @jordi.destroy!

    assert_equal [true, true], delete.then { [it, @deletion.at_once?] }
    assert_equal [0, 0], [Child.where(family: @family), Family.where(id: @family.id)].map(&:count)
    assert_not Contact.exists?(@merce.id)
    assert_empty Identity.where(email_address: %w[merce@example.com merce@work.example.com])
    assert_equal [0, 0], [Conversation.where(email_address: "merce@example.com"), Passkey.where(identity: identities(:merce).id)].map(&:count)
    assert_equal ["Persona Prova · merce@example.com", 1500], booking.payments.reload.sole.then { [Payment.find(it.id).payer, it.amount] }
    assert_equal [nil, nil, nil], booking.attendees.sole.reload.values_at(:name, :allergies, :child_id)
    assert_equal ["merce@example.com", "merce@work.example.com"], PhotoRefusal.standing.where(contact: nil).select { it.name == "Mercè Prova" }.map(&:email_address).sort
    assert_equal ["merce@example.com"], Subscription.where(contact: nil).pluck(:left_address)
  end

  test "the other adult keeps the account, and only the children that were chosen go" do
    assert delete(children: [@pau.id])

    assert_equal [@laia, @nil].map(&:id).sort, @jordi.reload.children.ids.sort
    assert_not Contact.exists?(@merce.id)
  end

  test "whoever is the only adult takes all the children along" do
    @jordi.update! family: nil
    assert delete(children: [])
    assert_empty Child.where(family_id: @family.id)
  end

  test "deleting one child takes it out of the sessions to come, also of those of the other parent, and nothing else" do
    booking = session_confirmed(@pau, @laia, by: @jordi)
    assert_equal [[booking, 1]], deletion(children: [@pau.id], account: false).coming.map { [it.booking, it.gone.size] }
    assert delete(children: [@pau.id], account: false)

    assert_equal ["confirmed", [@laia]], booking.reload.then { [it.state, it.pieces.map(&:child)] }
    assert_equal [true, false], [Contact.exists?(@merce.id), Child.exists?(@pau.id)]
  end

  test "sign-ups are cancelled, the money goes back, and the name waits until it is there" do
    booking = session_confirmed(@pau)
    pay_in_cash booking
    assert_equal [[1500, 0]], deletion.coming.map { [it.returned, it.kept] }

    travel 1.minute
    assert_equal [true, false], delete.then { [it, @deletion.at_once?] }
    assert_equal ["cancelled", "Mercè Prova"], [booking.reload.state, @merce.reload.name]
    assert_empty Child.where(id: @pau.id)
    look_for_unfinished_work
    assert_equal 0, Contact.let_go_of_those_who_asked

    pending = @merce.reload.pending_reimbursement
    assert pending.pay(seen: pending.mark, paid_by: members(:anna), paid_on: Date.current, payment_method: "transfer")
    look_for_unfinished_work
    travel 1.day
    assert_equal 1, Contact.let_go_of_those_who_asked
    assert_not Contact.exists?(@merce.id)
    assert_equal [nil, nil], booking.reload.values_at(:name, :email_address)
  end

  test "after the date the page says that the money does not go back" do
    pay_in_cash session_confirmed(@pau)
    travel_to Time.zone.local(2027, 1, 20, 12)
    assert_equal [[0, 1500]], deletion.coming.map { [it.returned, it.kept] }
  end

  test "a mail or a refund that has not left yet holds the name, and the messages are gone at once" do
    conversation
    session_confirmed(@pau)
    travel 1.minute
    assert_equal [true, false], delete.then { [it, @deletion.at_once?] }
    assert_empty Conversation.where(email_address: "merce@example.com")
    assert_equal %i[mail_to_send], @merce.reload.unfinished
    assert_equal 0, Contact.let_go_of_those_who_asked
    look_for_unfinished_work
    assert_equal 1, Contact.let_go_of_those_who_asked
  end

  test "a child that goes alone leaves nothing in the sessions where it was, and the parent stays there" do
    booking = session_confirmed(@pau, @laia)
    travel_to @session.ends_at + 1.day
    assert delete(children: [@pau.id], account: false)
    assert_equal [[nil, nil], ["Laia Inventada", @laia.id]], booking.attendees.reload.map { [it.name, it.child_id] }.sort_by { it.first.to_s }
    assert_equal "Persona Prova", booking.reload.name
  end

  test "a sign-up of an activity that was called off holds the name, also next to one that is cancelled now" do
    session_confirmed(@pau)
    called_off = booking(contact: @merce, email_address: "merce@example.com", people: [{category: "adult"}])
    assert called_off.take_places, called_off.errors.full_messages.to_s
    called_off.update_columns state: "confirmed", confirmed_at: Time.current
    assert_not_includes deletion.unfinished, :booked
    activities(:chestnuts).update_columns cancelled_at: Time.current
    assert_includes deletion.unfinished, :booked
  end

  test "whoever comes back before it is finished stays" do
    pay_in_cash session_confirmed(@pau)
    delete
    travel 1.day
    Current.reset
    conversation "Encara hi som!"
    assert_equal 0, Contact.let_go_of_those_who_asked
    assert_nil @merce.reload.asked_to_leave_at
  end

  test "lessons that are left keep the pupil" do
    travel_back
    Part.where(name: Part::PAID_ONLINE).find_each(&:switch_on)
    bought
    identity = identities(:elna)
    @deletion = Family::Deletion.new(identity)
    assert_equal %i[lessons_left], @deletion.unfinished - %i[mail_to_send]
    assert @deletion.carry_out
    assert_equal ["Elna Prova", false], [contacts(:elna).reload.name, @deletion.at_once?]
  end

  test "nothing is deleted when a part is refused" do
    booking = session_confirmed(@pau, @laia)
    booking.update_columns state: "held"
    booking.create_hold! ends_at: 10.minutes.from_now, due_at: 10.minutes.from_now
    booking.payments.create! amount: 3000, accepts: %w[card], way: "card", status: "open", due_at: 10.minutes.from_now

    assert_not delete(children: [@pau.id], account: false)
    assert_predicate @deletion.refusal, :present?
    assert Child.exists?(@pau.id)
  end

  test "somebody of the board loses the account and stays on the board" do
    conversation from: members(:anna).contact
    @deletion = Family::Deletion.new(identities(:anna))
    assert @deletion.carry_out

    assert_equal [members(:anna), nil], identities(:anna).reload.then { [it.member, it.contact] }
    assert_empty Conversation.where(email_address: "anna@example.com")
  end

  private

  def pay_in_cash(booking) = assert(booking.reload.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna)), booking.errors.full_messages.to_s)
  def deletion(**) = Family::Deletion.new(identities(:merce), **)
  def delete(...) = (@deletion = deletion(...)).carry_out
end
