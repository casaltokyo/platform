require "test_helper"
require "support/sheets"
require "support/sample_expenses"

class SheetExpensesTest < ActiveSupport::TestCase
  include InventedSheets
  include SampleExpenses

  LIST = %w[number issued_on paid_on supplier tax_id description note activity budget_line total tax charged_to_activity charged_to_grant official_type receipt]
  FORM = %w[when name activity supplier description note category issued_on total payment_method reimbursed receipt]
  LINE = {number: "F-1", issued_on: "20/3/2026", supplier: "Botiga de prova", description: "Carn", activity: "(2) Botifarrada-Carnestoltes", total: "¥1,500", charged_to_grant: "1.000", official_type: "Subministrament"}
  ANSWER = {when: "21/3/2026 10:00:01", name: "Anna", activity: "(2) Botifarrada-Carnestoltes", supplier: "BOTIGA", description: "Carn", category: "Menjar i begudes", issued_on: "20/3/2026", total: "1500", payment_method: "Altres", reimbursed: "Sí", receipt: "rebut-1.png"}
  LATER = ANSWER.merge(when: "21/11/2026 10:00:01", issued_on: "20/11/2026", activity: "(1) Funcionament regular", total: "700", payment_method: "Targeta del Casal", reimbursed: nil)

  setup do
    @roast = activity_on(Date.new(2026, 3, 15), "Botifarrada 2026")
    @picture = File.binread(draw(60, 40, ending: ".png"))
  end

  test "a line of a list is an approved expense of that year, with the receipt that the form has" do
    counts = bring lists: {"L2" => [LINE]}, form: [ANSWER]

    expense = here_as("L2 2")
    assert_equal ["approved", @roast, "L2", "2025-26", 1500, 1000, "casal", members(:anna), "SUBMINISTRAMENT", "F-1"],
      [expense.state, expense.activity, expense.grant_line, expense.grant_year.name, expense.total, expense.charged_to_grant, expense.payment_method, expense.submitted_by, expense.official_type, expense.number]
    assert_equal @picture, expense.receipt.download
    assert_equal 0, expense.owed
    assert_equal [1, 1, 1], counts.values_at(:lines_of_L2, :lines_of_form, :expenses_approved)
    assert_not_includes counts, :lines_of_form_in_no_list
  end

  test "one of September of 2025 stays out, and one of the first of October enters" do
    counts = bring lists: {"L1" => [LINE.merge(issued_on: "30/9/2025", activity: "Funcionament"), LINE.merge(issued_on: "1/10/2025", activity: "Funcionament")]}

    assert_equal [Date.new(2025, 10, 1)], imported.map(&:issued_on)
    assert_equal "running", imported.sole.activity.purpose
    assert_equal [1, "3"], counts.values_at(:lines_out_too_old, :lines_of_L1_without_receipt)
  end

  test "from October of 2026 an answer is an expense that waits for the treasurer" do
    counts = bring form: [ANSWER, LATER, LATER.merge(when: "3/3/2023 9:00:00", issued_on: "no ho sé", name: "?")]

    expense = here_as("form 21/11/2026 10:00:01")
    assert_equal ["sent", "running", "2026-27", "food", "casal", 700], [expense.state, expense.activity.purpose, expense.grant_year.name, expense.category, expense.payment_method, expense.total]
    assert_equal ["2", 1, 1], counts.values_at(:lines_of_form_in_no_list, :lines_out_too_old, :expenses_sent)
  end

  test "what somebody paid is owed only when the sheet says that it was not given back" do
    bring form: [LATER.merge(payment_method: "Altres", reimbursed: "Sí"), LATER.merge(when: "22/11/2026 10:00:00", payment_method: "Altres", reimbursed: "No")]
    assert_equal %w[casal own_pocket], imported.sort_by(&:submitted_at).map(&:payment_method)

    assert_nothing_kept(/\Aform.tsv has something in line 2, column reimbursed, that cannot be read\z/) { bring form: [LATER.merge(when: "23/11/2026 10:00:00", payment_method: "Altres")] }
  end

  test "of a line of a list the form says whether somebody is still owed, and an empty column stops" do
    assert_nothing_kept(/\Aform.tsv has something in line 2, column reimbursed, that cannot be read\z/) { bring lists: {"L2" => [LINE]}, form: [ANSWER.merge(reimbursed: nil)] }
    counts = bring lists: {"L2" => [LINE]}, form: [ANSWER.merge(reimbursed: "No")]

    assert_equal ["own_pocket", 1500, 1], [here_as("L2 2").payment_method, here_as("L2 2").owed, counts[:expenses_owed_to_somebody]]
  end

  test "one answer never pays somebody more than they paid" do
    owed = ANSWER.merge(reimbursed: "No")
    assert_nothing_kept(/\Aform.tsv has in line 2 what somebody is still owed, and L2.tsv line 2, L3.tsv line 2 together would pay more/) { bring lists: {"L2" => [LINE], "L3" => [LINE]}, form: [owed] }

    parts = {"L2" => LINE.merge(charged_to_activity: "1000"), "L3" => LINE.merge(charged_to_activity: "500", charged_to_grant: "500")}
    bring lists: {**parts.transform_values { [it] }, "L4" => [LINE.merge(supplier: "Sense nom")]}, form: [owed]
    assert_equal [1000, 500, 0], ["L2 2", "L3 2", "L4 2"].map { here_as(it).owed }
    assert_not here_as("L4 2").receipt.attached?
  end

  test "one that is here needs neither its activity nor its member any more" do
    lists = {lists: {"L2" => [LINE]}, form: [ANSWER, LATER]}
    bring(**lists)
    @roast.save_draft "ca", seen: @roast.newest_edition("ca").mark, by: nil, title: "Un altre nom", blocks: []
    members(:anna).update! name: "Un altre nom"
    assert_equal 2, assert_no_difference(-> { Expense.count }) { bring(**lists) }[:expenses_same]
  end

  test "more than two files, another way to pay and a Drive that does not answer stop" do
    assert_nothing_kept(/column receipt that leads nowhere/) { bring form: [LATER.merge(receipt: "rebut-1.png, rebut-1.png, rebut-1.png")] }
    assert_nothing_kept(/column payment_method, that cannot be read/) { bring form: [LATER.merge(payment_method: "Bitcoin")] }
    Fake::GoogleDriveGateway.fail_with ApplicationGateway::Unavailable.new
    assert_nothing_kept(/\ADrive does not answer/) { bring form: [LATER.merge(receipt: "https://drive.google.com/open?id=invented-file-of-drive-0001")] }
  end

  test "nothing leaves with every part on, not even a question to the assistant, and then a person asks for it" do
    assert OpenRouterGateway.ready?(part: :expenses)
    assert_nothing_leaves(files: true) { bring lists: {"L2" => [LINE]}, form: [ANSWER, LATER] }

    assert_difference(-> { Proposal.count }, 1) { assert_equal 1, Sheets::Expenses.ask_for_readings }
    assert_equal 0, Sheets::Expenses.ask_for_readings
  end

  test "a second import brings nothing new, also when one was deleted here" do
    2.times { bring lists: {"L2" => [LINE]}, form: [ANSWER, LATER] }
    assert_equal 2, imported.size
    here_as("L2 2").destroy!

    counts = assert_no_difference(-> { Expense.count }) { bring lists: {"L2" => [LINE]}, form: [ANSWER, LATER.merge(note: "Una altra cosa")] }
    assert_equal [1, 1], counts.values_at(:expenses_deleted_here, :expenses_changed_there)
    assert_nothing_kept(/\AL2.tsv has another expense in line 2 than the last time\z/) { bring lists: {"L2" => [LINE.merge(number: "F-9")]} }
  end

  test "of two receipts of one day and amount, the shop says which one it is" do
    other = ANSWER.merge(when: "21/3/2026 11:00:00", supplier: "Una altra", receipt: "rebut-2.png")
    bring lists: {"L2" => [LINE, LINE.merge(supplier: "Sense nom")]}, form: [ANSWER, other], receipts: {"rebut-1.png" => @picture, "rebut-2.png" => File.binread(draw(80, 40, ending: ".png"))}

    assert_equal @picture, here_as("L2 2").receipt.download
    assert_not here_as("L2 3").receipt.attached?
  end

  test "a receipt comes from Drive, and one that is not there stops before anything is written" do
    id = "invented-file-of-drive-0001"
    link = "https://drive.google.com/open?id=#{id}"
    assert_nothing_kept(/\Aform.tsv has something in column receipt that leads nowhere, in lines 2\z/) { bring form: [LATER.merge(receipt: link)] }

    Fake::GoogleDriveGateway.files = [{entry: GoogleDriveGateway::Entry.new(id:, name: "a", content_type: "image/png"), folder: "x", content: @picture}]
    bring form: [LATER.merge(receipt: "#{link}, rebut-1.png"), LATER.merge(when: "23/11/2026 9:00:00", receipt: "-")]
    first, second = imported.sort_by(&:submitted_at)
    assert_equal [@picture, @picture, true], [first.receipt.download, first.payment_proof.download, first.several_receipts?]
    assert_not second.receipt.attached?
  end

  test "a file of the folder can have a long name with a dot in it" do
    name = "2026-11-20-botifarrada-supermercat.v2.png"
    bring form: [LATER.merge(receipt: name)], receipts: {name => @picture}
    assert_equal @picture, imported.sole.receipt.download
  end

  test "a day says which activity it is, and otherwise the nearest one with that name" do
    second = activity_on(Date.new(2026, 9, 12), "Botifarrada")
    bring lists: {"L2" => [LINE, LINE.merge(issued_on: "10/9/2026"), LINE.merge(activity: "12/9/2026")]}
    assert_equal [@roast, second, second], [2, 3, 4].map { here_as("L2 #{it}").activity }
  end

  test "what leads nowhere is said all at once, by line" do
    assert_nothing_kept(/\AL2.tsv has something in column activity that leads nowhere, in lines 2, 4. form.tsv has something in column name that leads nowhere, in lines 2\z/) do
      bring lists: {"L2" => [LINE.merge(activity: "Res"), LINE, LINE.merge(activity: nil)]}, form: [LATER.merge(name: "Persona Desconeguda")]
    end
    bring form: [LATER.merge(name: "Persona Desconeguda")], members: "Persona Desconeguda\tbernat@example.com\n"
    assert_equal members(:bernat), imported.sole.submitted_by
  end

  test "the lists have to add up to what was sent" do
    assert_nothing_kept(/\Aexpenses\/L2.tsv has 1000 as its charged_to_grant, and totals.tsv says 1001\z/) { bring lists: {"L2" => [LINE]}, totals: "L2\t1\t1001\n" }
    assert_nothing_kept(/\Aexpenses\/L2.tsv has 1 as its lines, and totals.tsv says 2\z/) { bring lists: {"L2" => [LINE]}, totals: "L2\t2\t1000\n" }
    assert_nothing_kept(/\Aexpenses\/totals.tsv does not say how many lines L2 has\z/) { bring lists: {"L2" => [LINE]}, totals: "" }
    assert_nothing_kept(/\Aexpenses\/totals.tsv says that L3 has 2 lines, and expenses\/L3.tsv is missing or empty\z/) { bring lists: {"L2" => [LINE]}, totals: "L2\t1\t1000\nL3\t2\t1000\n" }
    assert_nothing_kept(/\Aexpenses\/totals.tsv says that form has 1 lines/) { bring lists: {"L2" => [LINE]}, totals: "L2\t1\t1000\nform\t1\t\n" }
    assert_nothing_kept(/that does not fit: charged_to_grant/) { bring lists: {"L2" => [LINE.merge(charged_to_grant: "9000")]} }
    assert_nothing_kept(/\Aexpenses\/members.tsv has to say/) { bring lists: {"L2" => [LINE]}, treasurer: nil }
  end

  private

  def bring(lists: {}, form: [], receipts: {"rebut-1.png" => @picture}, members: "", treasurer: "bernat@example.com", totals: nil)
    totals ||= [*lists.map { |name, lines| [name, lines.size, lines.sum { it[:charged_to_grant].delete(".").to_i }] }, ["form", form.size, nil]].map { "#{it.join("\t")}\n" }.join
    members += "*\t#{treasurer}\n" if treasurer
    in_folder({**lists.to_h { |name, lines| ["expenses/#{name}.tsv", table(LIST, *lines)] }, "expenses/form.tsv" => table(FORM, *form), "expenses/totals.tsv" => "list\tlines\tcharged_to_grant\n#{totals}",
      "expenses/members.tsv" => "name\temail\n#{members}", **receipts.transform_keys { "receipts/#{it}" }}) { Sheets::Expenses.new(folder: it).run }
  end

  def imported = Expense.where(id: ImportedRecord.where(source: "expenses").select(:record_id)).to_a
  def here_as(id) = ImportedRecord.find_by!(source: "expenses", outside_id: id).record

  def assert_nothing_kept(message, &)
    error = assert_no_difference(-> { Expense.count + ImportedRecord.count + GrantYear.count + ActiveStorage::Blob.count }) { assert_raises(Wix::Counted::Stopped, &) }
    assert_match message, error.message
    assert_no_match(/@|Botiga|Desconeguda/, error.message)
  end
end
