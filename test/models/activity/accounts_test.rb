require "test_helper"
require "support/donating"
require "support/query_count"
require "support/sample_bookings"
require "support/sample_expenses"
require "support/sample_lesson_packs"

class Activity::AccountsTest < ActiveSupport::TestCase
  include Donating
  include QueryCount
  include SampleBookings
  include SampleExpenses
  include SampleLessonPacks

  setup do
    LegalText.write_missing
    Expense.delete_all
    @party = activity_on(Date.new(2026, 11, 14), "Castanyada de prova")
  end

  test "what came in less what was spent is what is left, and a refund lowers it" do
    payment = by_hand(283_500)
    approved activity_choice: @party.id, total: 200_000
    assert_equal [283_500, 200_000, 83_500], numbers

    payment.return_money "requested", amount: 3_000
    assert_equal [280_500, 200_000, 80_500], numbers
  end

  test "what Stripe keeps is a cost, also of what went back" do
    payment = paying(activity: activities(:chestnuts))
    stripe_says "payment_intent.succeeded", payment
    assert_equal [3_000, 108, 2_892], numbers(activities(:chestnuts))

    payment.reload.return_money "requested"
    assert_equal [0, 108, -108], numbers(activities(:chestnuts))
  end

  test "a fee that Stripe has not told yet is named" do
    payment = paying(activity: activities(:chestnuts))
    Fake::StripeGateway.fee = nil
    stripe_says "payment_intent.succeeded", payment

    assert_equal [1, 0], accounts(activities(:chestnuts)).then { [it.income.fees_to_come, it.fees] }
  end

  test "a donation is income of the running of the year in which it was paid, without what went back" do
    gift = donated(5_000)
    running = GrantYear.covering(Date.current).standing_activities.find_by!(purpose: "running")
    assert_equal running, gift.activity
    gift.payments.sole.return_money "mistake", amount: 1_000, note: "Prova"

    income = accounts(running).income
    assert_equal [4_000, 0, 4_000, 4_000, 108], [income.of_donations, income.of_participants, income.of_the_rest, income.total, income.fees]
  end

  test "a pack of lessons is income of the adult classes of the year in which it was paid" do
    pack = bought
    income = accounts(activities(:adult_classes)).income

    assert_equal activities(:adult_classes), pack.activity
    assert_equal [pack.price, 0, pack.price], [income.of_lesson_packs, income.of_sign_ups, income.total]
    pack.last_payment.return_money "requested", amount: 1_000
    assert_equal pack.price - 1_000, accounts(activities(:adult_classes)).income.total
  end

  test "the receipts of another entity, and those that wait, are in no sum" do
    expense = sent_from_outside(total: 300)
    assert expense.approve(by: members(:bernat), seen: expense.version, activity_choice: @party.id)
    sent activity_choice: @party.id, total: 70
    approved activity_choice: @party.id, total: 1_100, charged_to_activity: 1_000, left_out_because: "Menjar"
    accounts = accounts(@party)

    assert_equal [0, 1_000, -1_000], numbers
    assert_equal [70, 300], [accounts.waiting, accounts.paid_by_others]
    assert_equal accounts.spent, Activity::Budget.new(@party).spent
  end

  test "the accounts of a year have the activities in which money moved, with as many queries for many as for a few" do
    approved activity_choice: @party.id, total: 1_000
    approved activity_choice: "running", total: 2_000
    activity_on Date.new(2026, 11, 20), "Sense diners"
    before = activity_on(Date.new(2026, 9, 30), "L'any d'abans")
    OtherIncome.create! activity: before, amount: 5, way: "cash", received_on: Date.new(2026, 9, 30), description: "Parada", added_by: members(:anna)

    assert_equal [[activities(:running), -2_000], [@party, -1_000]], in_year.map { [it.activity, it.balance] }
    by_hand 500
    few = queries { in_year.sum(&:balance) }
    3.times { |number| by_hand 1_000, activity: activity_on(Date.new(2026, 11, 21 + number), "Més #{number}") }
    assert_equal few, queries { assert_equal 5, in_year.size }
  end

  private

  def accounts(activity) = Activity::Accounts.of([activity]).sole
  def in_year = Activity::Accounts.in_year(grant_years(:year_2026))
  def numbers(activity = @party) = accounts(activity).then { [it.income.total, it.cost, it.balance] }

  def by_hand(amount, activity: @party)
    booking = Booking.new(activity:, name: "Persona Prova", language: "ca", state: "confirmed", contact: contacts(:elna)).tap { it.save! validate: false }
    Payment.create!(payable: booking, amount:, accepts: [], way: "cash", status: "succeeded", state: "done", due_at: Time.current, received_by: members(:anna), received_at: Time.current)
  end
end
