require "test_helper"
require "support/patufets"
require "support/sample_bookings"
require "support/sample_conversations"
require "support/sample_expenses"
require "support/sample_lesson_packs"
require "support/sent_photos"

# Each limit of the privacy policy, from both sides.
class RetentionJobTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include Patufets
  include SampleBookings
  include SampleConversations
  include SampleExpenses
  include SampleLessonPacks
  include SentPhotos

  # The financial year of TODAY, from 1 April 2026.
  LAST_DAY_OF_ACCOUNTS = Time.zone.local(2037, 3, 31, 12)

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    @activity.update! starts_at: 1.month.from_now, ends_at: 1.month.from_now + 3.hours, sign_up_closes_at: 3.weeks.from_now
  end

  test "who came to an activity is known for three years, and then only how many they were" do
    @activity.update! asks: %w[photos children phone]
    booking = confirmed(phone: "090-0000-0000", people: [{category: "minor", name: "Nil Prova", age: 9, photos_allowed: false}, {category: "adult", name: "Quim Prova"}])
    booking.update_columns browser: "browser"
    known = -> { [*booking.reload.values_at(:contact_id, :name, :email_address, :phone, :browser), *booking.attendees.reload.sort_by(&:category).flat_map { [it.name, it.age] }].compact.size }

    assert_equal [8, 0], around(@activity.ends_at + 3.years, "bookings", 1) { known.call }
    assert_equal "confirmed", booking.state
    assert_equal %w[adult minor], booking.attendees.map(&:category).sort
  end

  test "a family that takes back its yes to photos is heard for a session of long ago, whenever it says so" do
    two_weeks_before_the_session
    [@pau, @laia].each { it.update! photos_allowed: true }
    booking = session_confirmed(@pau, @laia)
    came = [@pau, @laia].map { |child| booking.attendees.find_by!(child:) }
    @pau.update! photos_allowed: false
    photo = photos(:hill).tap { it.update_columns created_at: @session.starts_at + 1.hour }
    travel_to @session.ends_at + 3.years + 1.day
    retain
    assert_equal [false, true], came.map { it.reload.photos_allowed }

    @laia.update! photos_allowed: false
    assert_includes Activity.find(@session.id).photo_refusals(photo).map(&:record), @laia
  end

  test "a night that stops halfway leaves nothing of anybody for ever" do
    booking = confirmed
    pack = bought
    sale = PastSale.create!(contact: contacts(:merce), kind: "shop", title: "Samarreta", sold_at: Time.current)
    gift = Donation.create!(amount: 1000, language: "ca", name: "Persona Prova", email_address: "persona@example.com", contact: contacts(:roger))
    row = contacts(:merce).subscriptions.create!(subject: "general", source: "site")
    {booking => :forget_words_of_payments, pack => :forget_words_of_payments, gift => :forget_words_of_payments, sale => :update_columns}.each do |record, last|
      record.payments.create! accepts: [], amount: 100, way: "cash", status: "succeeded", state: "done", received_at: Time.current, received_by: members(:anna), due_at: Time.current
      record.payments.reset
      record.define_singleton_method(last) { |*| raise Interrupt }
      assert_raises(Interrupt) { record.forget_person }
      kept = record.class.find(record.id)
      assert_equal [true, nil], [kept.contact_id.present?, kept.payments.order(:created_at).last.person], record.class.name
    end

    row.define_singleton_method(:consent) { raise Interrupt }
    assert_raises(Interrupt) { row.outlive_contact }
    assert_predicate Subscription.find(row.id).contact_id, :present?
  end

  test "the text that somebody accepted goes with the subscription, or neither does" do
    contacts(:merce).subscribe %w[general], source: "site", **Consent.question(:newsletter, language: "ca").to_consent
    row = contacts(:merce).subscriptions.sole
    row.leave :asked
    travel_to 4.years.from_now
    Consent.set_callback :destroy, :before, stop = -> { raise Interrupt }
    assert_raises(Interrupt) { Subscription.forget_old }
    assert Subscription.exists?(row.id)
  ensure
    Consent.skip_callback :destroy, :before, stop
  end

  test "somebody who asks for money, or still has to get it, is known until that is over" do
    asking, owed = Array.new(2) { paying.tap { stripe_says "payment_intent.succeeded", it }.reload }
    asking.payable.refund_requests.create! payment: asking, amount: 100
    owed.return_money "requested", amount: 100
    travel_to @activity.ends_at + 4.years
    retain

    assert_equal ["Persona Prova"] * 2, [asking, owed].map { it.payable.reload.name }
    asking.payable.refund_requests.sole.update! state: "refused", answer: "No"
    owed.refunds.sole.update! state: "done", refunded_at: Time.current
    retain
    assert_equal [nil, nil], [asking, owed].map { it.payable.reload.name }
    assert_equal ["Persona Prova"] * 2, [asking, owed].map { it.reload.person }
  end

  test "whoever paid for an activity that was cancelled is known until the board gives the money back" do
    booking = confirmed
    assert booking.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna))
    @activity.update_columns cancelled_at: Time.current
    travel_to @activity.ends_at + 4.years
    retain
    assert_equal ["Persona Prova", [booking]], [booking.reload.name, Activity::RefundList.new(@activity.reload).bookings]

    booking.give_back_all by: members(:anna)
    Refund.update_all state: "done", refunded_at: Time.current
    retain
    assert_nil booking.reload.name
  end

  test "a refusal of photos stays however old, and goes once it is lifted" do
    standing, lifted = %w[a b].map { PhotoRefusal.create! name: "Persona Prova", email_address: "#{it}@example.com", source: "photo_page" }
    lifted.lift by: members(:anna)
    travel_to 20.years.from_now
    retain
    assert_equal [true, false], [standing, lifted].map { PhotoRefusal.exists? it.id }
  end

  test "who took the list of what changed is known for three years" do
    taken = ChangesExport.create!(member: members(:anna), list: "payments", since: 1.day.ago, number: 0)
    assert_equal [true, false], around(3.years.from_now, "changes_exports", 1) { ChangesExport.exists? taken.id }
  end

  test "a payment stays past ten years while somebody waits for an answer about it, or the board owes it" do
    asking, owed = Array.new(2) { confirmed.tap { |booking| assert booking.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna)) } }
    payments = [asking, owed].map { it.reload.last_payment }
    request = asking.refund_requests.create!(payment: payments.first, amount: 100)
    asking.update_columns state: "cancelled", cancelled_at: Time.current
    @activity.update_columns cancelled_at: Time.current
    travel_to LAST_DAY_OF_ACCOUNTS + 1.year
    retain
    assert_equal [true, true, true], [RefundRequest.exists?(request.id), *payments.map { Payment.exists?(it.id) }]

    request.update_columns state: "refused"
    owed.reload.give_back_all by: members(:anna)
    Refund.update_all refunded_at: Time.current, state: "done"
    retain
    assert_equal [false, false], payments.map { Payment.exists?(it.id) }
  end

  test "a payment asks again what it still owes once nobody else can change it" do
    booking = confirmed
    assert booking.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna))
    payment = Payment.find(booking.reload.last_payment.id)
    booking.refund_requests.create! payment:, amount: 100
    assert_not payment.forget
    assert Payment.exists?(payment.id)
  end

  test "a pack with its lessons goes with its payment after ten years" do
    pack = with_given(1)
    travel_to LAST_DAY_OF_ACCOUNTS + 1.day
    retain
    assert_equal [false, 0, 0], [LessonPack.exists?(pack.id), Lesson.where(lesson_pack_id: pack.id).count, Payment.where(payable_id: pack.id).count]
  end

  test "what else says who had to do with an activity goes with it" do
    code = @activity.ticket_codes.create!(price: 0, uses: 1, note: "Per a la Dolors", added_by: members(:anna))
    GuestExport.take GuestList.new(@activity), by: members(:anna), allergies: true
    limit = @activity.ends_at + 3.years

    assert_equal [[1, "Per a la Dolors"], [0, nil]], around(limit, "guest_exports", 1) { [GuestExport.count, code.reload.note] }
    assert TicketCode.exists?(code.id)
  end

  test "a pack of lessons, and what was sold in the old site, lose the person after three years" do
    pack = bought
    pack.update_columns note: "Ho deixa", expires_on: Date.new(2027, 2, 1)
    sale = PastSale.create!(contact: contacts(:merce), kind: "shop", title: "Samarreta", sold_at: Time.zone.local(2027, 2, 1, 12))
    sale.payments.create! accepts: [], amount: 3000, way: "old_site", status: "succeeded", state: "done", received_at: sale.sold_at, due_at: sale.sold_at

    assert_equal [[true, "Ho deixa"], [false, nil]], around(Time.zone.local(2030, 2, 2), "lesson_packs", 1) { [pack.reload.contact_id.present?, pack.note] }
    assert_equal [nil, "Mercè Prova · merce@example.com"], [sale.reload.contact, sale.payments.sole.payer]
    assert_equal "Elna Prova · elna@example.com", pack.payments.sole.payer
  end

  test "who got a notice or an issue is known for three years, and then only that it left" do
    notice = guest_notices(:thanks)
    delivery = notice.deliveries.create!(contact: contacts(:merce), state: "sent", batch: notice.batches.create!(state: "done", due_at: Time.current))

    assert_equal [[true, "sent"], [false, "sent"]], around(3.years.from_now, "notice_deliveries", 1) { [delivery.reload.contact_id.present?, delivery.state] }
  end

  test "a personal link goes three years after it ended, but not while receipts hang from it" do
    link = outside_link
    link.update! expires_at: 1.day.from_now
    used = outside_link person: "Remei"
    sent_from_outside personal_link: used

    assert_equal [[true, true], [false, true]], around(1.day.from_now + 3.years, "personal_links", 1) { [link, used].map { PersonalLink.exists?(it.id) } }
  end

  test "the name of whoever sent photos goes after three years, and the photos stay" do
    sender = sender("Remei Prova", activity: activities(:walk))
    photo = send_photo(from: sender)

    assert_equal ["Remei Prova", nil], around(3.years.from_now, "photo_senders", 1) { sender.reload.name }
    assert Photo.exists?(photo.id)
  end

  test "a receipt that came by Discord is forgotten 30 days after it was copied" do
    receipt = DiscordReceipt.create!(member: members(:anna), outside_id: "1", filename: "rebut.jpg", sent_at: Time.current, state: "done", due_at: Time.current)
    assert_equal [true, false], around(30.days.from_now, "discord_receipts", 1) { DiscordReceipt.exists? receipt.id }
  end

  # 2026-12-01 is in the year that ends on 31 March 2027.
  test "receipts and what was paid back go ten years after the end of their financial year, with their files" do
    expense = approved(receipt(60, 40))
    files = [expense.receipt, expense.picture].map { it.blob.service.path_for(it.key) }
    pay expense.reload.reimbursement, on: Date.current
    travel_to Date.new(2027, 4, 1).noon
    next_year = approved(issued_on: Date.current, payment_method: "casal")

    travel_to LAST_DAY_OF_ACCOUNTS
    retain
    assert_equal [true, true, [true, true]], [Expense.exists?(expense.id), Reimbursement.exists?(expense.reimbursement_id), files.map { File.exist? it }]

    travel 1.day
    perform_enqueued_jobs(only: [ActiveStorage::PurgeJob, StoredFileJob]) { assert_match(/expenses 3, reimbursements 2/, retain) }
    assert_equal [false, false, [false, false], true], [Expense.exists?(expense.id), Reimbursement.exists?(expense.reimbursement_id), files.map { File.exist? it }, Expense.exists?(next_year.id)]
  end

  test "what is still owed for a receipt keeps it, however old" do
    expense = approved
    travel_to LAST_DAY_OF_ACCOUNTS + 5.years
    retain
    assert Expense.exists?(expense.id)
  end

  test "a refund of the next year goes a year after its payment, and says until then who got it" do
    payment = paying
    stripe_says "payment_intent.succeeded", payment
    path = payment.reload.order_details.then { it.blob.service.path_for(it.key) }
    travel_to Time.zone.local(2027, 4, 2, 12)
    refund = payment.return_money("requested", amount: 500)
    refund.update! state: "done", refunded_at: Time.current
    booking = payment.payable

    travel_to LAST_DAY_OF_ACCOUNTS
    retain
    assert_equal [true, true, true], [Payment.exists?(payment.id), Booking.exists?(booking.id), File.exist?(path)]

    travel 1.day
    perform_enqueued_jobs(only: [ActiveStorage::PurgeJob, StoredFileJob]) { retain }
    assert_equal [false, false, false], [Payment.exists?(payment.id), Booking.exists?(booking.id), File.exist?(path)]
    assert_equal [nil, 500, "Persona Prova · #{payment.email_address || "persona1@example.com"}"], refund.reload.then { [it.payment, it.amount, it.payer] }

    travel_to LAST_DAY_OF_ACCOUNTS + 1.year
    retain
    assert Refund.exists?(refund.id)
    travel 1.day
    assert_match(/refunds 1/, retain)
    assert_not Refund.exists?(refund.id)
  end

  test "a refund that begins while the payments are read keeps its payment" do
    payment = paying.tap { stripe_says "payment_intent.succeeded", it }.reload
    payment.return_money "requested", amount: 500
    assert_not payment.forget
    assert_equal payment, payment.refunds.sole.reload.payment
  end

  test "one refund that has outlived its payment hides no other payment" do
    old, unpaid = paying.tap { stripe_says "payment_intent.succeeded", it }.reload, confirmed
    old.return_money("places_full", amount: 100).tap { it.update_columns refunded_at: nil, payment_id: nil }
    paid = confirmed
    assert paid.money_came(way: "cash", received_at: Time.current, seen: paid.total, by: members(:anna))

    assert_equal [true, false], [unpaid, paid].map { it.in? Booking.without_money }
    travel_to LAST_DAY_OF_ACCOUNTS + 1.day
    retain
    assert_not Payment.exists?(old.id)
  end

  test "the financial year is a setting" do
    original = Rails.configuration.x.financial_year_begins_in
    Rails.configuration.x.financial_year_begins_in = 1
    expense = approved payment_method: "casal"

    travel_to Time.zone.local(2036, 12, 31, 12)
    retain
    assert Expense.exists?(expense.id)
    travel 1.day
    retain
    assert_not Expense.exists?(expense.id)
  ensure
    Rails.configuration.x.financial_year_begins_in = original
  end

  test "the log says how many, and never who" do
    confirmed
    conversation
    travel_to @activity.ends_at + 4.years
    said = retain

    assert_match(/Retention: .*bookings 1, .*conversations 2/, said)
    ["Prova", "example.com", "calçotada", "@"].each { assert_not_includes said, it }
  end

  test "a rule that fails does not stop the others, and the job says so" do
    conversation
    travel_to 4.years.from_now
    said = stub_const(Retention, :RULES, Retention::RULES.merge(allergies: -> { raise ArgumentError, "Persona Prova" })) do
      retain { assert_raises(ArgumentError) { RetentionJob.new.perform } }
    end

    assert_match(/allergies failed/, said)
    assert_not_includes said, "Persona Prova"
    assert_empty Conversation.all
  end

  private

  # What the block says a minute before and a minute after the limit, once the job has run.
  def around(limit, rule, number)
    travel_to limit - 1.minute
    assert_match(/\b#{rule} 0\b/, retain)
    before = yield
    travel_to limit + 1.minute
    assert_match(/\b#{rule} #{number}\b/, retain)
    [before, yield]
  end

  # Gives what the job wrote in its log.
  def retain
    written = StringIO.new
    logger, ActiveJob::Base.logger = ActiveJob::Base.logger, ActiveSupport::Logger.new(written)
    block_given? ? yield : RetentionJob.new.perform
    written.string
  ensure
    ActiveJob::Base.logger = logger
  end

  def pay(reimbursement, on:)
    assert reimbursement.pay(seen: reimbursement.mark, paid_by: members(:bernat), paid_on: on, payment_method: "transfer"), reimbursement.errors.full_messages.to_s
  end
end
