require "application_system_test_case"
require "support/journey"
require "support/sample_expenses"

# A receipt from the photo to what is owed to whoever paid it.
class ReceiptJourneyTest < ApplicationSystemTestCase
  include SampleExpenses
  include Journey

  setup do
    travel_to SampleExpenses::TODAY
    @walk = activity_on(Date.new(2026, 10, 4), "Passejada")
  end

  test "a photo is read, confirmed by who paid and approved by the treasurer, and waits to be paid back" do
    on_a_phone
    as members(:anna)
    visit gestio_expenses_path
    attach_file "Fes una foto del rebut", draw(600, 400), make_visible: true
    assert_text "S'està llegint el rebut"
    let_the_platform_work
    assert_text "Comprova el que hi ha marcat", wait: 8
    assert_field "Total (¥)", with: "1100"
    choose "Passejada (4/10/2026)"
    choose "Jo, de la meva butxaca", exact: false
    click_on "Envia"
    assert_text "Despesa de 1.100 ¥ enviada"

    on_a_computer
    as members(:bernat)
    visit edit_gestio_expense_path(Expense.last)
    click_on "Desa i aprova"
    assert_text "aprovada"

    visit gestio_reimbursements_path
    click_on "Anna Prova"
    assert_text "1.100 ¥"
    assert_equal ["approved", @walk, 1_100], Expense.last.then { [it.state, it.activity, it.reimbursement.items.sum(&:owed)] }
  end

  test "a receipt that the grant would refuse says why, and the treasurer still decides" do
    on_a_computer
    expense = sent(receipt(600, 400), issued_on: Date.new(2026, 11, 20))
    twin = sent(receipt(500, 400), issued_on: Date.new(2026, 11, 20))
    assert_operator twin.warnings.size, :>, 0

    as members(:bernat)
    visit edit_gestio_expense_path(twin)
    assert_selector "#warnings, [aria-labelledby=warnings]", text: /\S/
    click_on "Desa i aprova"
    assert_text "aprovada"
    assert_equal %w[sent approved], [expense, twin].map { it.reload.state }
  end
end
