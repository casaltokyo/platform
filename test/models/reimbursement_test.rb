require "test_helper"
require "support/sample_bookings"
require "support/sample_expenses"

class ReimbursementTest < ActiveSupport::TestCase
  include SampleBookings
  include SampleExpenses

  setup { @anna, @bernat = members(:anna, :bernat) }

  test "four approved expenses of one person are one reimbursement, and paying it closes the four" do
    expenses = [1_100, 250, 3_000, 40].map { approved total: it }
    pending = Reimbursement.pending.sole
    assert_equal [@anna.contact, 4_390, expenses], [pending.contact, pending.owed, pending.items]

    assert pay(pending)
    assert_equal ["paid", 4_390, @bernat, Date.new(2026, 11, 30), "transfer", "Anna Prova"], pending.reload.values_at(:state, :amount, :paid_by, :paid_on, :payment_method, :person)
    assert expenses.each(&:reload).all?(&:reimbursed?)

    later = approved total: 7
    assert_not_equal pending, later.reimbursement
    assert_equal [7, 4_390], [Reimbursement.pending.sole.owed, pending.reload.owed]
  end

  test "a sheet of four people and twelve expenses gives what each one is owed" do
    people = [@anna, @bernat, *%w[Clara Daniela].map { Member.create!(name: "#{it} Prova", email_address: "#{it.downcase}@example.com", added_by: @anna) }]
    amounts = [[1_100, 2_300, 900], [12_600, 50, 480], [3_300, 700, 6_050], [1, 20, 300]]
    people.zip(amounts).each { |person, totals| totals.each { |total| approved_for person, total: } }

    assert_equal [["Anna Prova", 4_300], ["Bernat Prova", 13_130], ["Clara Prova", 10_050], ["Daniela Prova", 321]], Reimbursement.pending.for_list.map { [it.name, it.owed] }.sort
  end

  test "only what is approved and was paid from somebody's own pocket is owed" do
    draft receipt(60, 40)
    sent
    approved payment_method: "casal"
    refused = sent
    refused.refuse by: @bernat, seen: refused.version, reason: "Falta el nom"
    assert_equal %w[approved approved draft refused sent sent], Expense.order(:state).pluck(:state)
    assert_empty Reimbursement.pending

    approved
    assert_equal 1_100, Reimbursement.pending.sole.owed
  end

  test "of a receipt that is split over two activities each share is owed once" do
    {"running" => 600, "adult_classes" => 500}.each { |activity_choice, charged_to_activity| approved activity_choice:, charged_to_activity: }
    assert_equal 1_100, Reimbursement.pending.sole.owed
  end

  test "one that is no longer approved leaves the pending one, which goes away when it is empty" do
    first, second, third = approved(total: 100), approved(total: 20), approved(total: 3)
    pending = Reimbursement.pending.sole

    assert first.correct(by: @bernat, seen: first.version, total: 150)
    assert_equal ["sent", nil, 23], [first.state, first.reimbursement, pending.reload.owed]
    assert first.approve(by: @bernat, seen: first.version)
    assert_equal [pending, 173], [first.reimbursement, pending.reload.owed]

    assert second.refuse(by: @bernat, seen: second.version, reason: "No es llegeix")
    assert third.replace_receipt(Expense::Arrival.new(receipt(50, 40)), by: @bernat, seen: third.version)
    assert_equal [first], pending.reload.items

    assert first.correct(by: @bernat, seen: first.version, payment_method: "casal")
    assert first.approve(by: @bernat, seen: first.version)
    assert_empty Reimbursement.pending
  end

  test "another share of the same receipt changes what is owed, and it stays approved" do
    expense = approved
    assert expense.correct(by: @bernat, seen: expense.version, charged_to_activity: 400)

    assert_predicate expense, :approved?
    assert_equal 400, Reimbursement.pending.sole.owed
  end

  test "one that is paid does not change with its expenses" do
    expense = approved
    paid = expense.reimbursement
    assert pay(paid)
    expense.reload

    assert expense.correct(by: @bernat, seen: expense.version, total: 1_500)
    assert_equal [paid, 1_100, 0], [expense.reimbursement, paid.reload.amount, paid.owed]
    assert expense.approve(by: @bernat, seen: expense.version)
    assert_equal [paid, "paid", 1_100, 1_500], [expense.reimbursement, paid.reload.state, paid.amount, paid.owed]
    assert_empty Reimbursement.pending

    assert expense.refuse(by: @bernat, seen: expense.version, reason: "Repetida")
    assert_not expense.delete_unsent(seen: expense.version)
    assert_equal ["Ja s'ha reemborsat, i per això no es pot esborrar."], expense.errors[:base]
    assert Expense.exists?(expense.id)
  end

  test "what was approved after the page was opened is not paid unseen, and waits in a new one" do
    read = approved
    pending = read.reimbursement
    seen = pending.mark
    later = approved total: 50
    # Its note no longer fits, as when its activity gets a longer name.
    later.update_columns note: "a" * 2_000
    assert_not later.valid?

    assert pay(pending, seen:)
    assert_equal ["paid", 1_100, [read]], [pending.state, pending.amount, pending.items]
    assert_equal [50, [later]], Reimbursement.pending.sole.then { [it.owed, it.items] }
  end

  test "nothing is paid when something that was read has changed, or is not owed any more" do
    changed, kept = approved, approved(total: 50)
    pending = kept.reimbursement
    [{charged_to_activity: 400}, {total: 900}].each do |fields|
      seen = pending.reload.mark
      assert changed.correct(by: @bernat, seen: changed.version, **fields)
      assert_raises(Reimbursement::Conflict) { pay pending, seen: }
      assert_equal ["pending", nil], pending.reload.values_at(:state, :amount)
    end
    assert pay(pending)
    assert_equal 50, pending.amount
  end

  test "a button that is pressed twice pays once" do
    approved
    pending = Reimbursement.pending.sole
    again = Reimbursement.find(pending.id)
    assert pay(pending)

    assert_not pay(again, paid_by: @anna)
    assert_equal ["Algú altre ja l'ha apuntat com a pagat."], again.errors[:base]
    assert_equal @bernat, pending.reload.paid_by
  end

  test "a payment says how, on which day and by whom" do
    approved
    pending = Reimbursement.pending.sole
    {payment_method: ["", "crypto"], paid_on: ["", "2026-12-02", "2020-01-01"], paid_by: [nil]}.each do |field, wrong|
      wrong.each do |value|
        assert_not pay(pending, field => value), "#{field}: #{value}"
        assert_includes pending.errors.attribute_names, field
        assert_predicate pending, :pending?
      end
    end
    assert_predicate pending.reload, :pending?
  end

  test "a payment that is undone makes what is still owed wait again, with what came meanwhile" do
    kept, withdrawn = approved(total: 100), approved(total: 20)
    paid = kept.reimbursement
    assert pay(paid)
    assert withdrawn.reload.refuse(by: @bernat, seen: withdrawn.version, reason: "Repetida")
    approved total: 3
    kept.update_columns note: "a" * 2_000

    assert paid.undo_payment
    assert_not Reimbursement.exists?(paid.id)
    assert_equal 103, Reimbursement.pending.sole.owed
    assert_nil withdrawn.reload.reimbursement
    assert_not Reimbursement.pending.sole.undo_payment
  end

  test "two contacts of one person have one that is pending" do
    approved
    other = contacts(:roger)
    pending = Reimbursement.create!(contact: other)
    Expense.find(approved_for(@bernat, total: 5).id).update_columns reimbursement_id: pending.id
    Reimbursement.pending.where(contact: @bernat.contact).destroy_all
    @anna.contact.pending_reimbursement.update! test_data: true
    Contact::Merge.new(@anna.contact, other).call

    assert_equal [@anna.contact, 1_105, false], Reimbursement.pending.sole.then { [it.contact, it.owed, it.test_data] }
    assert_not Reimbursement.exists?(pending.id)
  end

  test "what a contact is owed and the places that they booked move together" do
    approved
    contact = @anna.contact
    booking = held(contact:)
    Contact::Merge.new(contacts(:roger), contact).call

    assert_equal [contacts(:roger)] * 2, [booking.reload.contact, Reimbursement.pending.sole.contact]
  end

  test "somebody who is owed money is not deleted, and one who was paid leaves the name" do
    approved
    contact = @anna.contact
    assert_not contact.destroy
    assert_match(/Paga primer/, contact.errors[:base].sole)
    paid = Reimbursement.pending.sole
    assert pay(paid)

    assert contact.reload.destroy
    assert_equal [nil, "Anna Prova"], [paid.reload.contact, paid.name]
    approved
    assert_equal "Anna Prova", Reimbursement.pending.sole.name
  end

  test "what is real stays apart from what is invented" do
    invented = draft
    invented.update! test_data: true
    invented.submit(seen: invented.version, **filled)
    invented.approve(by: @bernat, seen: invented.version)
    assert_predicate Reimbursement.pending.sole, :test_data?

    approved
    assert_not_predicate Reimbursement.pending.sole, :test_data?
  end

  test "the name of who was paid is encrypted" do
    assert_not_includes Reimbursement.connection.select_value("SELECT person FROM reimbursements"), "Roger"
    assert_equal "Roger Prova", reimbursements(:spring).name
  end

  test "what was approved before there were reimbursements is found" do
    expense = approved
    Expense.where(id: expense).update_all reimbursement_id: nil
    Reimbursement.pending.delete_all
    require Rails.root.join("db/migrate/20261228160300_find_what_is_owed_already")

    2.times { FindWhatIsOwedAlready.new.up }
    assert_equal [expense], Reimbursement.pending.sole.items
  end

  private

  def approved_for(person, **fields)
    draft(by: person).tap do |expense|
      assert expense.submit(seen: expense.version, **filled(**fields)), expense.errors.full_messages.to_sentence
      assert expense.approve(by: @bernat, seen: expense.version)
    end
  end

  def pay(reimbursement, seen: reimbursement.reload.mark, **fields)
    reimbursement.pay(seen:, paid_by: @bernat, paid_on: Date.new(2026, 11, 30), payment_method: "transfer", **fields)
  end
end
