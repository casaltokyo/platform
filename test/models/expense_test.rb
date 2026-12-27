require "test_helper"
require "support/sample_expenses"

class ExpenseTest < ActiveSupport::TestCase
  include SampleExpenses

  test "a photo begins a draft, and sending it says who and when" do
    expense = draft(receipt(60, 40))

    assert_predicate expense, :draft?
    assert expense.submit(seen: 0, **filled)
    assert_equal ["sent", members(:anna), TODAY], [expense.state, expense.submitted_by, expense.submitted_at]
    assert_equal [expense], BoardNotice.where(kind: "expense_sent").map(&:subject)
  end

  test "it cannot be sent while something is missing, and stays a draft" do
    expense = draft

    assert_not expense.submit(seen: 0, **filled(supplier: " ", total: "", activity_choice: ""))
    assert_equal %i[activity_choice supplier total], expense.errors.attribute_names.sort
    assert_equal ["draft", "draft"], [expense.state, expense.reload.state]
    assert_empty BoardNotice.where(subject: expense)
  end

  test "a picture of an iPhone is kept as it is, next to one that a browser can show" do
    path = draw(400, 300, ending: ".png")
    expense = draft(upload(path))

    assert_equal File.binread(path), expense.receipt.download
    assert_equal ["image/png", "image/jpeg"], [expense.receipt.content_type, expense.picture.content_type]
    assert_equal [400, 300], Vips::Image.new_from_buffer(expense.picture.download, "").size
  end

  test "a PDF is a receipt, and a text is none" do
    assert_predicate draft(pdf).receipt, :attached?
    assert_not draft(pdf).picture.attached?

    refused = draft(upload(in_file("a.txt") { File.write it, "Gots" }))
    assert_not refused.persisted?
    assert_match(/no és una foto/, refused.errors[:receipt].sole)
  end

  test "a second version of the page cannot save over the first" do
    expense = sent
    expense.correct by: members(:bernat), seen: expense.version, number: "R-1"

    assert_raises(Expense::Conflict) { Expense.find(expense.id).approve(by: members(:anna), seen: expense.version - 1) }
    assert_equal ["sent", "R-1"], expense.reload.values_at(:state, :number)
  end

  test "two presses of approve approve once" do
    expense = sent
    seen = expense.version

    assert expense.approve(by: members(:bernat), seen:)
    travel 1.minute
    again = Expense.find(expense.id)
    assert_not again.approve(by: members(:anna), seen: again.version)
    assert_equal [members(:bernat), TODAY], [again.reload.decided_by, again.decided_at]
  end

  test "it is given back with a reason, and can be sent again" do
    expense = sent
    assert_not expense.refuse(by: members(:bernat), seen: expense.version, reason: " ")
    assert_equal "sent", expense.reload.state

    assert expense.refuse(by: members(:bernat), seen: expense.version, reason: "No es llegeix")
    assert_equal ["refused", "No es llegeix", members(:bernat)], [expense.state, expense.refusal_reason, expense.decided_by]

    assert expense.submit(seen: expense.version, supplier: "Una altra")
    assert_equal ["sent", nil, nil], expense.reload.values_at(:state, :refusal_reason, :decided_by_id)
  end

  test "with another total, what the treasurer worked out for the first is gone" do
    expense = sent(total: 1_100)
    assert expense.correct(by: members(:anna), seen: expense.version, charged_to_activity: 1_000, charged_to_grant: 900, tax: 100)
    expense.refuse by: members(:anna), seen: expense.version, reason: "El total no és aquest"
    assert expense.submit(seen: expense.version, supplier: "Una altra")
    assert_equal 1_000, expense.reload.charged_to_activity

    expense.refuse by: members(:anna), seen: expense.version, reason: "El total no és aquest"
    assert expense.submit(seen: expense.version, total: 800), expense.errors.full_messages.to_sentence
    assert_equal [nil, nil, nil, 800], expense.reload.values_at(:charged_to_activity, :charged_to_grant, :tax, :total)
  end

  test "a change in what was approved asks for the approval again, and one for the books does not" do
    expense = approved
    assert expense.correct(by: members(:bernat), seen: expense.version, number: "R-1", activity_choice: "running", issued_on: "2026-11-20")
    assert_equal "approved", expense.reload.state

    {total: 1_200, supplier: "Una altra", activity_choice: "adult_classes", payment_method: "casal", issued_on: "2026-11-21"}.each do |field, value|
      expense = approved
      assert expense.correct(:by => members(:bernat), :seen => expense.version, field => value)
      assert_equal ["sent", nil], expense.reload.values_at(:state, :decided_by_id), field
    end
  end

  test "another receipt asks for the approval again" do
    expense = approved(receipt(60, 40))
    assert expense.replace_receipt(Expense::Arrival.new(receipt(50, 40)), by: members(:anna), seen: expense.version)

    assert_equal "sent", expense.reload.state
    assert_equal [50, 40], Vips::Image.new_from_buffer(expense.picture.download, "").size
  end

  test "a photo that is cut short takes the place of none" do
    expense = approved(receipt(60, 40))
    %w[.jpg .png].each do |ending|
      whole = File.binread(draw(600, 400, ending:))
      cut = upload(in_file("tallada#{ending}") { File.binwrite it, whole.byteslice(0, whole.size / 2) })

      assert_not expense.replace_receipt(Expense::Arrival.new(cut), by: members(:anna), seen: expense.version), ending
      assert_equal "approved", expense.state
      assert_match(/malmesa/, expense.errors[:receipt].sole)
    end
    assert_equal [60, 40], Vips::Image.new_from_buffer(Expense.find(expense.id).receipt.download, "").size
  end

  test "only what nobody counts on can be deleted" do
    assert_predicate draft, :can_be_deleted?
    assert_not sent.can_be_deleted?
    assert_not approved.can_be_deleted?
    expense = sent
    assert_not expense.delete_unsent(seen: expense.version)
    assert Expense.exists?(expense.id)
  end

  test "a page from before somebody added the receipt cannot delete it" do
    expense = draft
    expense.replace_receipt Expense::Arrival.new(receipt(60, 40)), by: members(:bernat), seen: expense.version

    assert_raises(Expense::Conflict) { expense.delete_unsent(seen: expense.version - 1) }
    assert Expense.exists?(expense.id)
    assert expense.delete_unsent(seen: expense.version)
    assert_not Expense.exists?(expense.id)
  end

  test "an activity with expenses stays" do
    activity = activity_on(Date.new(2026, 11, 15), "Castanyada")
    sent activity_choice: activity.id

    assert_not activity.destroy
    assert Activity.exists?(activity.id)
  end

  test "what the Casal spends to run belongs to the grant year of its date, also a new one" do
    before = sent(issued_on: Date.new(2026, 9, 30))
    after = sent(issued_on: Date.new(2026, 10, 2))

    assert_equal ["2025-26", "2026-27"], [before, after].map { it.grant_year.name }
    assert_equal [before, after].map(&:grant_year), [before, after].map { it.activity.grant_year }
    assert_equal ["running"] * 2, [before, after].map { it.activity.purpose }
  end

  test "a new date takes it to the activity of another grant year" do
    expense = sent(issued_on: Date.new(2026, 10, 2))
    assert expense.correct(by: members(:anna), seen: expense.version, issued_on: Date.new(2026, 9, 30))

    assert_equal ["2025-26", "2025-26"], [expense.grant_year.name, expense.activity.grant_year.name]
  end

  test "an activity with a date brings its own grant year and line" do
    free = activity_on(Date.new(2026, 9, 20), "Castanyada")
    session = activity_on(Date.new(2026, 11, 20), "Classe", kind_name: "session")

    assert_equal ["2025-26", "L2"], sent(activity_choice: free.id, issued_on: Date.new(2026, 10, 2)).then { [it.grant_year.name, it.grant_line] }
    assert_equal ["2026-27", "L3"], sent(activity_choice: session.id).then { [it.grant_year.name, it.grant_line] }
    assert_equal %w[L1 L3], %w[running adult_classes].map { sent(activity_choice: it).grant_line }
  end

  test "from an activity of the year before to what runs the Casal, the date of the receipt decides again" do
    expense = sent(activity_choice: activity_on(Date.new(2026, 9, 20), "Castanyada").id, issued_on: Date.new(2026, 10, 2))
    assert expense.correct(by: members(:anna), seen: expense.version, activity_choice: "running")

    assert_equal ["2026-27", "L1"], [expense.grant_year.name, expense.grant_line]
  end

  test "the grant year that the treasurer chose stays when something else changes" do
    before = GrantYear.beginning_in(2025)
    activity = activity_on(Date.new(2026, 11, 20), "Passejada")
    [sent(issued_on: Date.new(2026, 10, 2)), sent(issued_on: Date.new(2026, 10, 2), activity_choice: activity.id)].each do |expense|
      assert expense.correct(by: members(:anna), seen: expense.version, grant_year_id: before.id)
      assert expense.correct(by: members(:anna), seen: expense.version, activity_choice: expense.activity_choice, issued_on: Date.new(2026, 10, 3))
      assert_equal before, expense.reload.grant_year
      assert expense.correct(by: members(:anna), seen: expense.version, activity_choice: "adult_classes")
      assert_equal [before, before], [expense.reload.grant_year, expense.activity.grant_year]
    end
  end

  test "without its activity, an expense leaves the grant year and the line that followed from it" do
    dated = activity_on(Date.new(2026, 9, 20), "Castanyada").id
    [dated, "running"].each do |activity_choice|
      expense = sent_from_outside(activity_choice:, issued_on: Date.new(2026, 9, 25))
      assert_equal "2025-26", expense.grant_year.name
      assert_equal 1, Expense::Totals.new(expense.grant_year.expenses).waiting.count
      assert expense.correct(by: members(:anna), seen: expense.version, activity_choice: "", grant_year_id: expense.grant_year_id)
      assert_equal [nil, nil, nil], expense.reload.values_at(:activity_id, :grant_year_id, :grant_line)
    end
  end

  test "without its activity, an expense keeps the grant year and the line that the treasurer chose" do
    before = GrantYear.beginning_in(2025)
    expense = sent_from_outside(activity_choice: "running")
    assert expense.correct(by: members(:anna), seen: expense.version, grant_year_id: before.id, grant_line: "L4")
    ["", activity_on(Date.new(2026, 11, 20), "Passejada").id, "", "running"].each do |activity_choice|
      assert expense.correct(by: members(:anna), seen: expense.version, activity_choice:)
      assert_equal [before.id, "L4"], expense.reload.values_at(:grant_year_id, :grant_line), activity_choice
    end
  end

  test "a line and a type that are chosen together with another activity and category stay" do
    expense = sent(activity_choice: activity_on(Date.new(2026, 11, 20), "Passejada").id)
    expense.correct by: members(:anna), seen: expense.version, category: "fees"
    expense.correct by: members(:anna), seen: expense.version, grant_line: "L4", official_type: "ALTRES"
    assert expense.correct(by: members(:anna), seen: expense.version, activity_choice: "running", grant_line: "L2", category: "food", official_type: "SERVEI PROFESSIONAL")

    assert_equal ["L2", "SERVEI PROFESSIONAL"], expense.reload.values_at(:grant_line, :official_type)
  end

  test "what followed from a change that was refused does not pass for a choice in the next one" do
    old = activity_on(Date.new(2026, 9, 20), "Castanyada")
    [sent, approved, sent_from_outside(activity_choice: "running")].each do |expense|
      ["", old.id].each do |activity_choice|
        refused, again = Array.new(2) { Expense.find(expense.id) }
        assert_not refused.correct(by: members(:anna), seen: refused.version, activity_choice:, category: "fees", total: "")
        assert_equal again.slice(:grant_year_id, :grant_line, :official_type), refused.slice(:grant_year_id, :grant_line, :official_type)
        shown = refused.slice(:grant_year_id, :grant_line, :official_type).symbolize_keys
        assert again.correct(by: members(:anna), seen: again.version, **shown, activity_choice: "adult_classes", category: "taxes", total: 1_100)
        assert_equal [grant_years(:year_2026).id, "L3", "ALTRES"], again.reload.values_at(:grant_year_id, :grant_line, :official_type)
        again.correct by: members(:anna), seen: again.version, activity_choice: "running", category: ""
      end
    end
  end

  test "a change that is refused after another that was saved keeps what that one chose" do
    expense = sent
    assert expense.correct(by: members(:anna), seen: expense.version, grant_line: "L2")
    assert expense.correct(by: members(:anna), seen: expense.version, grant_line: "L4")
    assert_not expense.refuse(by: members(:anna), seen: expense.version, reason: " ")
    assert_equal "L4", expense.grant_line
  end

  test "a grant year that was emptied, or that is not there, is asked for" do
    activity = activity_on(Date.new(2026, 11, 20), "Passejada")
    %w[running].push(activity.id).product(["", "none"]).each do |activity_choice, grant_year_id|
      expense = sent(activity_choice:)
      assert_not expense.correct(by: members(:anna), seen: expense.version, activity_choice:, grant_year_id:)
      assert_equal({grant_year_id: ["Tria l'any de la subvenció."]}, expense.errors.to_hash)
      assert_equal grant_years(:year_2026), expense.reload.grant_year
    end
  end

  test "the line that the treasurer chose stays when something else changes" do
    expense = sent
    expense.correct by: members(:anna), seen: expense.version, grant_line: "L4"
    expense.correct by: members(:anna), seen: expense.version, activity_choice: "adult_classes"

    assert_equal "L4", expense.reload.grant_line
  end

  test "the category gives the type of the Generalitat until somebody chooses another" do
    expense = sent
    expense.correct by: members(:anna), seen: expense.version, category: "fees"
    assert_equal "SERVEI PROFESSIONAL", expense.official_type

    expense.correct by: members(:anna), seen: expense.version, official_type: "ALTRES"
    expense.correct by: members(:anna), seen: expense.version, category: "food"
    assert_equal "ALTRES", expense.official_type
  end

  test "what is charged is never above the receipt" do
    expense = sent(total: 1_000)

    assert_equal [:charged_to_activity], wrong(expense, charged_to_activity: 1_001)
    assert_equal [:charged_to_grant], wrong(expense, charged_to_activity: 600, charged_to_grant: 601)
    assert_equal [:charged_to_other_grant], wrong(expense, charged_to_grant: 600, charged_to_other_grant: 401, other_grant: "Fundació de prova")
    assert_equal [:other_grant], wrong(expense, charged_to_other_grant: 400, other_grant: " ")
    assert_equal [:tax], wrong(expense, tax: 1_001, charged_to_other_grant: nil)
    assert_empty wrong(expense, charged_to_activity: 1_000, charged_to_grant: 600, charged_to_other_grant: 400, other_grant: "Fundació de prova", tax: 90)
  end

  test "without a word of the treasurer the grant pays what is left" do
    assert_equal 1_000, sent(total: 1_000).cost_to_grant
    assert_equal 700, Expense.new(total: 1_000, charged_to_activity: 700).cost_to_grant
    assert_equal 600, Expense.new(total: 1_000, charged_to_other_grant: 400).cost_to_grant
    assert_equal 0, Expense.new(total: 1_000, left_out_because: "Propines").cost_to_grant
  end

  test "the texts fit in the form of the Generalitat, the note with the name of the activity before it" do
    activity = activity_on(Date.new(2026, 11, 15), "Castanyada")
    expense = sent(activity_choice: activity.id)

    assert_equal [:description], wrong(expense, description: "a" * 256)
    assert_empty wrong(expense, description: "a" * 255, note: "a" * 988)
    assert_equal 1_000, expense.note_with_activity.length
    assert_equal [:note], wrong(expense, note: "a" * 989)
  end

  test "a Japanese tax number has 13 digits, and one from abroad has its own shape" do
    assert_equal "T1234567890123", Expense.new(tax_id: "Ｔ1234-5678-90123").tax_id
    assert_equal [:tax_id], wrong(sent, tax_id: "T123456789012")
    assert_empty wrong(sent, tax_id: "IE1234567X")
  end

  test "one from years ago still goes to another activity" do
    expense = sent(activity_choice: activity_on(Date.new(2026, 11, 20), "Passejada").id)
    travel 4.years
    assert expense.correct(by: members(:anna), seen: expense.version, activity_choice: "running"), expense.errors.full_messages.to_sentence

    assert_equal ["running", "L1", "2026-27"], [expense.reload.activity.purpose, expense.grant_line, expense.grant_year.name]
  end

  test "a date that cannot be right is refused" do
    assert_equal [:issued_on], wrong(sent, issued_on: Date.new(2026, 12, 2))
    assert_equal [:issued_on], wrong(sent, issued_on: Date.new(2016, 11, 20))
    assert_equal [grant_years(:year_2026)], GrantYear.all
  end

  private

  def wrong(expense, **fields)
    expense.assign_attributes fields
    expense.valid? ? [] : expense.errors.attribute_names.uniq
  end
end
