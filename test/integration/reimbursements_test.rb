require "test_helper"
require "support/sample_expenses"

class ReimbursementsTest < ActionDispatch::IntegrationTest
  include SampleExpenses

  setup { sign_in members(:bernat) }

  test "the list says what is owed to each person, and what was paid" do
    approved total: 1_000
    approved total: 100
    get gestio_reimbursements_path

    assert_select "#pending li", 1
    assert_select "#pending li", /Anna Prova\s+2 despeses\s+¥1,100|Anna Prova\s+2 despeses\s+1\.100 ¥/
    assert_select "#paid li", /Roger Prova\s+Pagat el 10 de maig de 2026 per Anna Prova \(per transferència\)\./
  end

  test "a member says that it was paid, and can undo it" do
    expense = approved
    pending = expense.reimbursement
    get gestio_reimbursement_path(pending)
    assert_select "a[href='#{edit_gestio_expense_path(expense)}']", "Botiga de prova"
    assert_select "select[name='reimbursement[paid_by_id]'] option[selected]", "Bernat Prova"
    pay pending

    assert_redirected_to gestio_reimbursements_path
    assert_equal ["paid", members(:anna), Date.new(2026, 11, 30), "cash"], pending.reload.values_at(:state, :paid_by, :paid_on, :payment_method)
    get edit_gestio_expense_path(expense)
    assert_select "#reimbursement a[href='#{gestio_reimbursement_path(pending)}']", "Ja es va reemborsar a Anna Prova."

    delete gestio_reimbursement_payment_path(pending)
    assert_redirected_to gestio_reimbursements_path
    get edit_gestio_expense_path(expense)
    assert_select "#reimbursement", "És al reemborsament pendent de: Anna Prova."
  end

  test "an expense that changed meanwhile is shown before anything is paid" do
    expense = approved
    pending = expense.reimbursement
    get gestio_reimbursement_path(pending)
    seen = mark_on_page
    expense.correct by: members(:bernat), seen: expense.version, charged_to_activity: 400
    pay pending, seen: seen

    assert_response :conflict
    assert_select "[role=alert]", /ha canviat d'import, mentre tenies la pàgina oberta/
    assert_select "input[name='reimbursement[payment_method]'][value=cash][checked]"
    assert_select "input[name='reimbursement[paid_on]'][value='2026-11-30']"
    assert_predicate pending.reload, :pending?
    pay pending, seen: mark_on_page
    assert_equal 400, pending.reload.amount
  end

  test "after a mistake in the date the same things are paid, and not what was approved meanwhile" do
    pending = approved.reimbursement
    get gestio_reimbursement_path(pending)
    seen = mark_on_page
    approved total: 50
    pay pending, seen: seen, paid_on: "2020-11-30"

    assert_response :unprocessable_content
    assert_select "#amount", /1[.,]100/
    assert_select "main li", 1
    pay pending, seen: mark_on_page
    assert_equal ["paid", 1_100], pending.reload.values_at(:state, :amount)
    assert_equal 50, Reimbursement.pending.sole.owed
  end

  test "the log does not say how much somebody is owed" do
    pending = approved.reimbursement
    get gestio_reimbursement_path(pending)
    assert_match(/\A\h{64}\z/, mark_on_page)
  end

  test "what is missing is asked for, and what was typed stays" do
    pending = approved.reimbursement
    pay pending, paid_on: "2026-12-24"

    assert_response :unprocessable_content
    assert_select "#paid_on-errors [role=alert]", "Aquesta data encara no ha arribat."
    assert_select "input[name='reimbursement[payment_method]'][value=cash][checked]"
    assert_predicate pending.reload, :pending?
  end

  test "paying twice, or what is not owed any more, says so" do
    expense = approved
    pending = expense.reimbursement
    2.times { pay pending, seen: Reimbursement.find(pending.id).mark }
    assert_response :unprocessable_content
    assert_select "[role=alert]", "Algú altre ja l'ha apuntat com a pagat."

    other = approved.reimbursement
    seen = other.mark
    Expense.approved.find_by!(reimbursement: other).then { it.refuse(by: members(:anna), seen: it.version, reason: "Repetida") }
    pay other, seen: seen
    assert_redirected_to gestio_reimbursements_path
    follow_redirect!
    assert_select "[role=alert]", /ja no hi és/
  end

  test "a payment that no longer agrees with its expenses says it" do
    expense = approved
    paid = expense.reimbursement
    pay paid
    get gestio_reimbursement_path(paid)
    assert_select "#amount"
    assert_select "#difference", 0
    get gestio_reimbursements_path
    assert_select "#paid li", /1[.,]100/ do |items|
      assert_not_includes items.first.text, "ara sumen"
    end

    expense.reload.correct(by: members(:anna), seen: expense.version, total: 900)
    expense.approve(by: members(:anna), seen: expense.version)
    get gestio_reimbursement_path(paid)
    assert_select "#amount", /1[.,]100/
    assert_select "#difference", /900/
    get gestio_reimbursements_path
    assert_select "#paid li", /ara sumen 900/
  end

  test "somebody who is owed money keeps the contact" do
    contact = approved.owed_to
    delete gestio_contact_path(contact)

    follow_redirect!
    assert_select "[role=alert]", "El Casal deu diners a aquesta persona. Paga primer el reemborsament pendent."
    assert Contact.exists?(contact.id)
  end

  test "no table and no form keeps the number of an account" do
    names = Reimbursement.column_names + OutsideEntity.column_names
    assert_includes names, "payment_method"
    assert_empty names.grep(/account|bank|iban|note/)

    get gestio_reimbursement_path(approved.reimbursement)
    assert_equal %w[payment_method paid_on paid_by_id], css_select("main form [name^=reimbursement]").pluck("name").map { it[/\[(\w+)\]/, 1] }.uniq
  end

  private

  def mark_on_page = css_select("main input[name=seen]").sole["value"]

  def pay(reimbursement, seen: reimbursement.reload.mark, **fields)
    post gestio_reimbursement_payment_path(reimbursement), params: {seen:, reimbursement: {payment_method: "cash", paid_on: "2026-11-30", paid_by_id: members(:anna).id, **fields}}
  end
end
