require "application_system_test_case"
require "support/sample_expenses"

class EntityExpenseTest < ApplicationSystemTestCase
  include SampleExpenses

  setup { page.current_window.resize_to 390, 844 }
  teardown { page.current_window.resize_to 1280, 900 }

  test "somebody of another entity sends a receipt from a phone, and the board gives it back and then approves it" do
    link = outside_link
    visit outside_expenses_path(secret: link.secret)
    attach_file "Rebut", draw(600, 400)
    fill_in "Total (¥)", with: "1100"
    fill_in "Data del rebut", with: Date.new(2026, 11, 20)
    fill_in "Botiga o proveïdor", with: "Botiga de prova"
    fill_in "Què s'ha comprat?", with: "Gots de paper"
    click_on "Envia"
    assert_text "Hem rebut el teu rebut. Gràcies!"
    assert_selector "main li", text: "pendent de revisar"
    assert_no_sideways_scroll

    expense = link.expenses.sole
    expense.refuse by: members(:anna), seen: expense.version, reason: "No es llegeix"
    visit outside_expenses_path(secret: link.secret)
    assert_text "Motiu: No es llegeix"
    click_on "Corregeix-lo i envia'l"
    assert_field "Botiga o proveïdor", with: "Botiga de prova"
    click_on "Envia"
    assert_selector "main li", text: "pendent de revisar"

    sign_in members(:anna)
    visit edit_gestio_expense_path(expense)
    assert_text "No l'ha pagada el Casal, sinó Grup de prova."
    choose "Funcionament del Casal"
    click_on "Desa i aprova"
    assert_text "aprovada"
    assert_equal ["approved", "L1", nil], expense.reload.values_at(:state, :grant_line, :payment_method)
  end

  test "a member marks what is owed to a person as paid" do
    2.times { approved }
    sign_in members(:anna)
    visit gestio_reimbursements_path
    click_on "Anna Prova"
    choose "per transferència"
    click_on "Apunta"
    assert_text "apuntat com a pagat"
    assert_text "No es deu res a ningú."
    assert_no_sideways_scroll
    assert_equal 2_200, Reimbursement.order(:id).last.amount
  end

  private

  def assert_no_sideways_scroll = assert(evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"))
end
