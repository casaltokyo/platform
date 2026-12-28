require "test_helper"
require "support/sample_grant_year"

class GrantReportTest < ActiveSupport::TestCase
  include SampleGrantYear

  setup { fill_in_year }

  test "each line has the total worked out by hand, to the cent" do
    assert_equal({"L1" => ["6.85", "6.85"], "L2" => ["207.69", "176.54"], "L3" => ["49.84", "49.84"], "L4" => ["31.15", "31.15"]}, totals)
  end

  test "the euros of a line are those of its rows, and not of the sum of their yen" do
    assert_equal BigDecimal("207.68"), @year.euros(33_333)
    assert_equal BigDecimal("207.69"), report.line("L2").spent
  end

  test "a donation is other income of the running of the Casal, once" do
    running = @year.standing_activities.find_by!(purpose: "running")
    gift = Donation.create!(amount: 3_210, language: "ca", email_address: "donant@example.com", activity: running)
    Payment.create!(payable: gift, amount: 3_210, accepts: %w[card], way: "card", status: "succeeded", state: "done", due_at: Time.current, received_at: Time.current)

    rows = report.lines.flat_map(&:settlements).select { it.activity == running }
    assert_equal [["0.0", "0.0"], ["0.0", "20.0"]], rows.map { in_words(it.participants, it.others) }.sort
  end

  test "each concept adds up its rows, however its name is written, and all of them make the total" do
    concepts = report.line("L2").concepts

    assert_equal [["Sala", 1, "124.61", "93.46"], ["Tallers", 2, "83.08", "83.08"]], concepts.map { [it.name, it.count, *in_words(it.spent, it.charged)] }
    assert_equal report.line("L2").spent, concepts.sum(&:spent)
  end

  test "what does not count for the grant is apart, with its reason, and in no total" do
    row(@party.id, 7_000, left_out_because: "Menjar")
    sent activity_choice: @party.id, total: 9_000
    sent(activity_choice: @party.id, total: 500).update_columns left_out_because: "Menjar"
    report = self.report

    assert_equal ["Menjar"], report.left_out.map(&:left_out_because)
    assert_equal BigDecimal("207.69"), report.line("L2").spent
    assert_equal BigDecimal("56.07"), report.line("L2").spent_waiting
    assert_equal 3, report.line("L2").rows.blocks["A-H"].lines.size
  end

  test "a receipt of another entity counts, and one of another year does not" do
    expense = sent_from_outside(total: 1_605, issued_on: Date.new(2026, 11, 20))
    assert expense.approve(by: members(:bernat), seen: expense.version, activity_choice: @party.id)
    approved activity_choice: "running", total: 1_605, issued_on: Date.new(2026, 9, 30)

    assert_equal({"L1" => "6.85", "L2" => "217.69"}, totals.slice("L1", "L2").transform_values(&:first))
  end

  test "an approved expense without a line is told apart" do
    @glue.update_columns grant_line: nil

    assert_equal [@glue], report.without_line
    assert_equal BigDecimal("186.92"), report.line("L2").spent
  end

  test "above what was granted, the line says by how much" do
    assert_equal BigDecimal("26.54"), report.line("L2").charged_too_much
    @year.update! granted_l2: 180
    assert_equal 0, report.line("L2").charged_too_much
    assert_nil report.line("L4").charged_too_much
  end

  test "the income of the participants is next to the cost of their activity, once" do
    come_in @party, 32_100
    income @party, 1_605
    # A part of it was charged to another line.
    @glue.update_columns grant_line: "L1"

    settlements = report.lines.to_h { |line| [line.name, line.settlements.map { [it.activity, *in_words(it.spent, it.participants, it.others)] }] }
    assert_equal [[@party, "186.92", "200.0", "10.0"]], settlements["L2"]
    assert_includes settlements["L1"], [@party, "20.77", "0.0", "0.0"]
    assert_equal [nil, "L2"], %w[L2 L1].map { |line| report.line(line).settlements.find { it.activity == @party }.income_in }
  end

  test "a receipt charged to the year before its activity says which year has the income" do
    come_in @party, 32_100
    before = GrantYear.beginning_in(2025).tap { it.update! rate: 160 }
    @hall.update_columns grant_year_id: before.id

    settlement = GrantReport.new(before).line("L2").settlements.sole
    assert_equal [@party, 0, @year], [settlement.activity, settlement.participants, settlement.income_in]
  end

  test "it goes to the line where the activity has its rows" do
    come_in @party, 32_100
    [@paper, @glue, @hall].each { it.update_columns grant_line: "L3" }

    assert_equal 200, report.line("L3").settlements.find { it.activity == @party }.participants
  end

  test "what an activity without any row brought in is in no line" do
    walk = activity_on(Date.new(2026, 11, 28), "Passejada de prova")
    come_in walk, 5_000

    assert_equal [[walk, 5_000]], report.income_apart.map { |activity, income| [activity, income.total] }
    assert_not_includes report.lines.flat_map(&:settlements).map(&:activity), walk
  end

  test "the memorandum speaks of what was announced this year and of what has a row" do
    announced = activity_on(Date.new(2026, 11, 28), "Passejada de prova", announced_at: Time.current)
    activity_on(Date.new(2026, 11, 29), "Encara no se sap")
    activity_on(Date.new(2026, 9, 30), "L'any d'abans", announced_at: Time.current)

    assert_equal [@party, announced], report.activities.select(&:dated?)
    assert_equal %w[adult_classes running], report.activities.filter_map(&:purpose).sort
  end

  private

  def totals = report.lines.to_h { [it.name, in_words(it.spent, it.charged)] }
  def in_words(*amounts) = amounts.map { it.to_d.to_s("F") }

  def income(activity, amount) = OtherIncome.create!(activity:, amount:, way: "cash", received_on: Date.new(2026, 11, 15), description: "Parada", added_by: members(:anna))

  def come_in(activity, amount)
    booking = Booking.new(activity:, name: "Persona Prova", language: "ca", state: "confirmed").tap { it.save! validate: false }
    Payment.create!(payable: booking, amount:, accepts: [], way: "cash", status: "succeeded", state: "done", due_at: Time.current, received_by: members(:anna), received_at: Time.current)
  end
end
