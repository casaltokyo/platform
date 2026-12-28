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

  test "a child that goes leaves in each activity the answer about photos that its family gave last" do
    booking = session_confirmed(@pau, @laia)
    travel_to @session.ends_at + 1.day
    came = [@pau, @laia].map { |child| booking.attendees.find_by!(child:) }
    [[@pau, false], [@laia, true]].each { |child, answer| child.update! photos_allowed: answer }
    assert delete

    assert_equal [false, true], came.map { it.reload.photos_allowed }
    refused = Activity.find(@session.id).photo_refusals(photo_of_the_day).map(&:record)
    assert_equal [came.first], refused.grep(Attendee)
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
    assert_equal [[0, 0, 1500]], deletion.coming.map { [it.returned, it.asked, it.kept] }
  end

  test "the page says when somebody has to decide about the money: after a change of the Casal, or when a part had gone back" do
    booking = session_confirmed(@pau, @laia)
    pay_in_cash booking
    travel 1.minute
    assert_equal [[3000, 0, 0]], amounts
    booking.last_payment.refund_by_member(amount: 500, reason: "other", note: "Un detall", seen: 3000, by: members(:anna)).then { assert it.persisted?, it.errors.full_messages.to_s }
    assert_equal [[0, 1500, 0]], amounts(children: [@pau.id], account: false)
    assert_equal [[2500, 0, 0]], amounts

    @session.update_columns moved_at: Time.current
    travel_to Time.zone.local(2027, 1, 20, 12)
    assert_equal [[0, 2500, 0]], amounts
    delete
    assert_equal [2500, true], booking.reload.refund_requests.sole.then { [it.amount, it.waiting?] }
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

  test "whoever signs up for something before it is finished stays" do
    pay_in_cash session_confirmed(@pau)
    travel 1.minute
    delete
    travel 1.day
    booking = booking(contact: @merce, email_address: "merce@example.com")
    assert booking.take_places, booking.errors.full_messages.to_s
    assert_equal 0, Contact.let_go_of_those_who_asked
    assert_nil @merce.reload.asked_to_leave_at
  end

  test "whoever answers the mail about their money still leaves, once somebody of the board has read it" do
    session_confirmed(@pau)
    travel 1.minute
    delete
    look_for_unfinished_work
    travel 1.day
    Current.reset
    message = conversation "Al compte de sempre, gràcies."
    assert_equal [0, true], [Contact.let_go_of_those_who_asked, @merce.reload.asked_to_leave_at.present?]
    message.update_columns state: "answered"
    assert_equal 1, Contact.let_go_of_those_who_asked
    assert_not Contact.exists?(@merce.id)
  end

  test "a child that is saved before it is finished stays, with its parent" do
    @jordi.update! family: nil
    session_confirmed(@pau)
    travel 1.minute
    delete
    look_for_unfinished_work
    travel 1.day
    child = @merce.reload.family.children.create!(name: "Ona Inventada", birth_date: "2022-05-01", test_data: true)
    assert_equal 0, Contact.let_go_of_those_who_asked
    assert_equal [true, nil], [Child.exists?(child.id), @merce.reload.asked_to_leave_at]
  end

  test "a transfer that nobody has seen yet is waited for, and the page says so" do
    booking = session_confirmed(@pau)
    booking.update_columns way_to_pay: "transfer"
    assert_includes deletion.unfinished, :transfer_to_come
    travel 1.minute
    delete
    look_for_unfinished_work
    travel_to booking.reload.cancelled_at + 89.days
    assert_equal [0, %i[transfer_to_come]], [Contact.let_go_of_those_who_asked, @merce.reload.unfinished]
    travel 2.days
    assert_equal 1, Contact.let_go_of_those_who_asked
  end

  test "a transfer that comes after the family left goes back to who sent it" do
    booking = session_confirmed(@pau)
    booking.update_columns way_to_pay: "transfer"
    travel 1.minute
    delete
    look_for_unfinished_work
    travel 1.day
    Contact.let_go_of_those_who_asked
    assert booking.reload.money_came(way: "transfer", received_at: Time.current, seen: booking.total, amount: 1500, by: members(:anna)), booking.errors.full_messages.to_s
    look_for_unfinished_work
    assert_equal [1500, %i[money_owed]], [booking.last_payment.refunds.sole.amount, @merce.reload.unfinished & %i[money_owed]]
  end

  test "money that is still to go back holds the name" do
    travel_back
    Part.where(name: Part::PAID_ONLINE).find_each(&:switch_on)
    given_up, asking = Array.new(2) { paying(contact: @merce, email_address: "merce@example.com").tap { stripe_says "payment_intent.succeeded", it }.payable.reload }
    [given_up, asking].each { it.update_columns state: "cancelled", cancelled_at: Time.current }
    look_for_unfinished_work
    assert_empty @merce.reload.unfinished

    refund = given_up.last_payment.return_money("cancelled")
    assert_includes @merce.reload.unfinished, :money_to_return
    refund.update_columns state: "done", refunded_at: Time.current
    assert_empty @merce.reload.unfinished & %i[money_to_return]

    asking.refund_requests.create! payment: asking.last_payment, amount: 100
    assert_includes @merce.reload.unfinished, :money_to_return
  end

  test "the last adult stays while a child comes to something, also when an adult who left had signed it up" do
    session_confirmed(@pau, by: @jordi).update_columns contact_id: nil
    @jordi.update! family: nil
    assert_includes @merce.reload.unfinished, :booked
    assert_not @merce.destroy
    assert @merce.errors.of_kind?(:base, :children_booked)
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

  def photo_of_the_day = photos(:hill).tap { it.update_columns created_at: @session.starts_at + 1.hour }
  def pay_in_cash(booking) = assert(booking.reload.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna)), booking.errors.full_messages.to_s)
  def amounts(**) = deletion(**).coming.map { [it.returned, it.asked, it.kept] }
  def deletion(**) = Family::Deletion.new(identities(:merce), **)
  def delete(...) = (@deletion = deletion(...)).carry_out
end
