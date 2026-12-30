require "test_helper"
require "support/sample_expenses"
require "support/sample_plans"

class ManualsTest < ActionDispatch::IntegrationTest
  include SampleExpenses
  include SamplePlans

  setup do
    sign_in @anna = members(:anna)
    @manual = manuals(:winter_dinner)
  end

  test "the list has every yearly activity, and one without a manual gets it with a click" do
    get gestio_manuals_path
    assert_select "main li", 2
    assert_select "main li a[href='#{gestio_manual_path(@manual)}']", "Sopar d'hivern"
    post css_select("main li form").sole["action"]
    follow_redirect!
    assert_select "h1", "Castanyada"
    assert_select "#manual_tasks li", /Comprar les castanyes\s+2 dies abans · Anna Prova/
  end

  test "a manual says what to do and when, what it costs, what to buy, and the mails" do
    get gestio_manual_path(@manual)

    assert_select "#notes textarea", /pocs endolls/
    assert_equal ["Reservar la sala", "Fer el brou", "Donar les gràcies"], css_select("#manual_tasks h3").map(&:text)
    assert_select "#manual_tasks li", /90 dies abans · Anna Prova i Bernat Prova/
    assert_select "#manual_tasks li", /El dia abans · Voluntaris/
    assert_select "#manual_tasks li", /L'endemà · Ningú/
    assert_select "#budget_lines li", /Menjar: ¥60,000|Menjar: 60\.000 ¥/
    assert_select "#shopping_items li", /Galets: 1,5 kg/
    assert_select "#shopping_items li", /1,5 kg per a 40 persones/
    assert_select "#suppliers a[href^='tel:']", "03-0000-0000"
    assert_select "#mail_texts [lang=ja]", "土曜日にお会いしましょう。"
    assert_select "#new-activity a", "Crea la primera"
  end

  test "each form of a manual names its own errors and hints" do
    get gestio_manual_path(@manual)

    ids = css_select("[id]").pluck("id")
    described = css_select("form [aria-describedby]").flat_map { it["aria-describedby"].split }
    assert_empty ids.tally.select { |_, times| times > 1 }
    assert_operator described.size, :>, 10
    assert_empty described - ids
  end

  test "each piece is added, changed and deleted, and a wrong one is said next to its field" do
    post gestio_manual_manual_tasks_path(@manual), params: {manual_task: {name: "Escombrar", days: "2", side: "after", responsible_id: "", role: ""}}
    assert_redirected_to gestio_manual_path(@manual, anchor: "manual_tasks")
    task = @manual.manual_tasks.find_by!(name: "Escombrar")
    assert_equal(-2, task.days_before)

    get edit_gestio_manual_manual_task_path(@manual, task)
    assert_select "input[name='manual_task[days]'][value='2']"
    assert_select "option[value=after][selected]"
    patch gestio_manual_manual_task_path(@manual, task), params: {settings_read:, manual_task: {name: "Escombrar", days: "", side: "after"}}
    assert_response :unprocessable_content
    assert_select "#manual_task_days_before_errors [role=alert]", "no pot estar en blanc"
    patch gestio_manual_manual_task_path(@manual, task), params: {settings_read:, manual_task: {name: "Escombrar bé", days: "0", side: "after"}}
    assert_equal ["Escombrar bé", 0], task.reload.values_at(:name, :days_before)

    post gestio_manual_budget_lines_path(@manual), params: {budget_line: {name: "menjar", price: "", quantity: "1"}}
    assert_response :unprocessable_content
    assert_select "#budget_line_name_errors [role=alert]", "no està disponible"
    post gestio_manual_shopping_items_path(@manual), params: {shopping_item: {name: "Pa", quantity: "7", unit: "barres", people: ""}}
    post gestio_manual_suppliers_path(@manual), params: {supplier: {name: "Forn", link: "javascript:alert(1)"}}
    assert_response :unprocessable_content
    post gestio_manual_mail_texts_path(@manual), params: {mail_text: {name: "Gràcies", days: "", side: "before", body_ca: "Gràcies!"}}
    assert_equal [["Pa", 7], nil], [@manual.shopping_items.last.values_at(:name, :quantity), @manual.mail_texts.find_by!(name: "Gràcies").days_before]

    assert_difference -> { @manual.manual_tasks.count }, -1 do
      delete gestio_manual_manual_task_path(@manual, task)
    end
    assert_redirected_to gestio_manual_path(@manual, anchor: "manual_tasks")
  end

  test "a piece that somebody else changed meanwhile is not saved over" do
    line = budget_lines(:hall)
    get edit_gestio_manual_budget_line_path(@manual, line)
    other = BudgetLine.find(line.id)
    assert other.save_settings({price: 25_000}, read: other.settings_read, by: members(:bernat))
    patch gestio_manual_budget_line_path(@manual, line), params: {settings_read:, budget_line: {name: line.name, price: "1", quantity: "1"}}

    assert_response :unprocessable_content
    assert_select "form [role=alert]", /Bernat Prova ho ha canviat/
    assert_equal 25_000, line.reload.price
  end

  test "a piece is only found through its owner" do
    get edit_gestio_activity_budget_line_path(activities(:chestnuts), budget_lines(:hall))
    assert_response :not_found
  end

  test "the activity of this year is last year's on another day, with the tasks of the manual" do
    last = dinner_on("2026-11-28T18:00")
    get gestio_manual_path(@manual)
    assert_select "#new-activity input[name=starts_at][value='2027-11-28T18:00']"
    shown = css_select("#new-activity input[name=activity_id]").sole["value"]
    dinner_on("2026-11-29T18:00", title: "Afegit mentrestant")
    post gestio_manual_activities_path(@manual), params: {activity_id: shown, starts_at: "2027-12-12T18:00"}

    created = Activity.last
    assert_redirected_to gestio_activity_tasks_path(created)
    assert_not_equal last, created
    assert_equal ["Sopar d'hivern", @manual.series], [created.name, created.series]
    assert_equal({"Reservar la sala" => "2027-09-13", "Fer el brou" => "2027-12-11", "Donar les gràcies" => "2027-12-13"}, days_of(created.tasks))
  end

  test "after a year without it, the day that is proposed is still to come" do
    dinner_on("2025-01-05T18:00")
    get gestio_manual_path(@manual)
    assert_select "#new-activity input[name=starts_at][value='2027-01-05T18:00']"
  end

  test "an activity without tasks points at those of its manual, when it has some" do
    dinner = dinner_on("2026-11-12T18:00")
    get gestio_activity_tasks_path(dinner)
    assert_select "main p a[href='#{gestio_activity_manual_path(dinner)}']", "Mira-les i afegeix-les"
    @manual.manual_tasks.destroy_all
    get gestio_activity_tasks_path(dinner)
    assert_select "main p", "Encara no hi ha cap tasca."
  end

  test "the first activity of a manual is created in the list of activities" do
    get gestio_activities_path(serie: @manual.series_id)
    assert_select "select[name='record[series_id]'] option[selected]", "Sopar d'hivern"
    post gestio_activities_path, params: {edition: {title: "Sopar d'hivern", language: "ca"}, record: {kind_name: "free", starts_at: "2027-12-12T18:00", ends_at: "2027-12-12T21:00", series_id: @manual.series_id}}
    assert_equal 3, Activity.last.tasks.count
  end

  test "an activity and its manual take from each other what is ticked, and only once" do
    dinner = dinner_on("2027-12-12T18:00")
    @manual.manual_tasks.create! name: "Comprar espelmes", days_before: 3
    @manual.suppliers.create! name: "Floristeria de prova"
    dinner.budget_lines.create! name: "Flors", price: 500
    get gestio_activity_manual_path(dinner)

    assert_select "#from_manual li", 2
    assert_select "#from_manual li", /Tasca: Comprar espelmes · 3 dies abans/
    assert_select "#to_manual li", /Partida: Flors · /
    assert_select "main", /pocs endolls.*Recordatori · 3 dies abans/m
    pieces = css_select("#from_manual input[checked]").pluck("value").first(1)
    assert_equal "activity", css_select("#from_manual input[name=to]").sole["value"]
    assert_equal "manual", css_select("#to_manual input[name=to]").sole["value"]
    2.times { patch gestio_activity_manual_path(dinner), params: {to: "activity", pieces:} }
    follow_redirect!
    assert_equal [1, 0], [dinner.tasks.where(name: "Comprar espelmes").count, dinner.suppliers.where(name: "Floristeria de prova").count]
    assert_select "#from_manual li", 1

    pieces = css_select("#to_manual input[checked]").pluck("value")
    2.times { patch gestio_activity_manual_path(dinner), params: {to: "manual", pieces:} }
    follow_redirect!
    assert_equal 500, @manual.budget_lines.find_by!(name: "Flors").price
    assert_select "#to_manual", /El manual té tot el que hi ha/
  end

  test "a manual that was deleted while the page was open is not written again" do
    dinner = dinner_on("2027-12-12T18:00")
    @manual.destroy!
    %w[activity manual].each do |to|
      patch gestio_activity_manual_path(dinner), params: {to:, pieces: ["task_x"]}
      follow_redirect!
      assert_select "[role=alert]", /No s'ha desat res/
    end
    assert_not Manual.exists?(series: @manual.series)
  end

  test "an activity whose series has no manual begins it, and one without a series says where to choose it" do
    activity = activities(:chestnuts)
    get gestio_activity_manual_path(activity)
    assert_select "main", /encara no té manual/
    post gestio_activity_manual_path(activity)
    assert_equal ["Comprar les castanyes"], activity.reload.manual.manual_tasks.map(&:name)

    activity.manual.destroy!
    dinner_on("2127-10-30T18:00", series: activity.series).tasks.create! name: "D'un altre any", due_on: "2127-10-30"
    post gestio_activity_manual_path(activity)
    assert_equal ["Comprar les castanyes"], activity.reload.manual.manual_tasks.map(&:name)

    get gestio_activity_manual_path(activities(:dinner))
    assert_select "main", /no és de cap activitat de cada any/
  end

  test "the purchases of an activity are for those who come" do
    dinner = dinner_on("2027-12-12T18:00", places: 80)
    get gestio_activity_supplies_path(dinner)

    assert_select "#shopping_items", /per a 80 persones/
    assert_select "#shopping_items h3", "Galets: 3 kg"
    assert_select "#shopping_items li", /1,5 kg per a 40 persones/
    assert_select "#shopping_items h3", "Fregona: 1"
    assert_select "#suppliers h3", "Cuines de prova: Forns de lloguer"
    post gestio_activity_shopping_items_path(dinner), params: {shopping_item: {name: "Pa", quantity: "7"}}
    assert_redirected_to gestio_activity_supplies_path(dinner)
  end

  test "the budget shows what was spent, and an expense without a line gets one from there" do
    activity = activity_on(Date.new(2026, 11, 20), "Castanyada petita")
    activity.budget_lines.create! name: "Menjar", price: 2_000
    expense = approved(activity_choice: activity.id, total: 2_500)
    get gestio_activity_budget_path(activity)
    assert_select "#total td", {count: 2}
    assert_select "tbody tr", /Sense partida/
    assert_equal ["", "Menjar"], css_select("#unplaced option").pluck("value")
    form = css_select("#unplaced form").sole
    patch form["action"], params: {seen: form.at("input[name=seen]")["value"], budget_line: "Menjar"}

    assert_redirected_to gestio_activity_budget_path(activity)
    follow_redirect!
    assert_equal ["Menjar", "approved"], expense.reload.values_at(:budget_line, :state)
    assert_select "tbody tr", 1
    assert_select "tbody tr", /500.*de més/m
    assert_select "#unplaced", 0
    activity.budget_lines.create! name: "Zero encara"
    approved budget_line: "Una altra"
    get edit_gestio_expense_path(expense)
    assert_equal ["Menjar", "Zero encara", "Una altra"], css_select("#budget-lines option").pluck("value")

    patch gestio_expense_budget_line_path(expense), params: {seen: "0", budget_line: "Menjar"}
    assert_response :conflict
  end

  test "a line of the budget of an activity is changed and deleted from its budget" do
    activity = activities(:chestnuts)
    line = budget_lines(:chestnuts)
    get edit_gestio_activity_budget_line_path(activity, line)
    patch gestio_activity_budget_line_path(activity, line), params: {settings_read:, budget_line: {name: "Castanyes", price: "950", quantity: "5"}}
    assert_redirected_to gestio_activity_budget_path(activity)
    assert_equal 950, line.reload.price
    delete gestio_activity_budget_line_path(activity, line)
    assert_redirected_to gestio_activity_budget_path(activity)
    assert_empty activity.budget_lines.reload
  end

  test "a manual that is deleted leaves the tasks of its activities" do
    dinner = dinner_on("2027-12-12T18:00")
    delete gestio_manual_path(@manual)
    assert_redirected_to gestio_manuals_path
    assert_equal 3, dinner.tasks.count
    assert_empty BudgetLine.where(owner_type: "Manual")
  end

  test "the notes are saved" do
    get gestio_manual_path(@manual)
    patch gestio_manual_path(@manual), params: {settings_read: css_select("#notes input[name=settings_read]").sole["value"], manual: {notes: "Porteu regletes."}}
    assert_equal "Porteu regletes.", @manual.reload.notes
  end

  private

  def settings_read = css_select("form input[name=settings_read]").sole["value"]
end
