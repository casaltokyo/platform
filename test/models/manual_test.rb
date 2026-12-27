require "test_helper"
require "support/sample_plans"

class ManualTest < ActiveSupport::TestCase
  include SamplePlans

  setup do
    travel_to Time.zone.local(2027, 1, 10, 12)
    @manual = manuals(:winter_dinner)
    @anna, @bernat = members(:anna, :bernat)
  end

  test "a new activity of the series takes the manual, with its dates counted back from its own" do
    dinner = dinner_on("2027-12-12T18:00")

    assert_equal({"Reservar la sala" => "2027-09-13", "Fer el brou" => "2027-12-11", "Donar les gràcies" => "2027-12-13"}, days_of(dinner.tasks))
    booking = dinner.tasks.find_by!(name: "Reservar la sala")
    assert_equal ["Truca al matí.", @anna, @bernat, nil, false], [booking.details, booking.responsible, booking.second_responsible, booking.role, booking.done?]
    assert_equal "Voluntaris", dinner.tasks.find_by!(name: "Fer el brou").role
    assert_equal [["Lloguer de la sala", 20_000], ["Menjar", 60_000]], dinner.budget_lines.map { [it.name, it.planned] }.sort
    assert_equal %w[Fregona Galets], dinner.shopping_items.map(&:name).sort
    assert_equal ["Cuines de prova", "03-0000-0000", "cuines@example.com"], dinner.suppliers.sole.values_at(:name, :phone, :email_address)
  end

  test "an activity that is over or has no series takes nothing, and nobody who left has work" do
    assert_empty dinner_on("2026-12-12T18:00").pieces
    assert_empty dinner_on("2027-12-12T18:00", series: nil).pieces

    assert @bernat.remove(by: @anna)
    booking = dinner_on("2027-12-12T18:00").tasks.find_by!(name: "Reservar la sala")
    assert_equal [@anna, nil], [booking.responsible, booking.second_responsible]
  end

  test "moving the day moves the open tasks and not the finished ones" do
    dinner = dinner_on("2027-12-12T18:00")
    dinner.tasks.find_by!(name: "Reservar la sala").finish by: @anna
    dinner.reload.update! starts_at: "2027-12-19T18:00", ends_at: "2027-12-19T21:00"

    assert_equal({"Reservar la sala" => "2027-09-13", "Fer el brou" => "2027-12-18", "Donar les gràcies" => "2027-12-20"}, days_of(dinner.tasks.reload))
  end

  test "a duplicated activity brings its budget, its purchases, its suppliers and its tasks" do
    original = dinner_on("2026-12-12T18:00", series: nil)
    original.budget_lines.create! name: "Local", price: 9_000, note: "Es paga abans"
    original.shopping_items.create! name: "Pa", quantity: 7, people: 60
    original.suppliers.create! name: "Forn de prova", phone: "090-0000-0000"
    original.tasks.create!(name: "Comprar el pa", due_on: "2026-12-10", responsible: @anna, details: "Set barres").finish by: @anna
    copy = original.reload.duplicate(by: @anna, starts_at: "2027-12-12T18:00")

    assert_equal ["Local", 9_000, "Es paga abans"], copy.budget_lines.sole.values_at(:name, :price, :note)
    assert_equal ["Pa", 7, 60], copy.shopping_items.sole.values_at(:name, :quantity, :people)
    assert_equal "090-0000-0000", copy.suppliers.sole.phone
    task = copy.tasks.sole
    assert_equal ["Comprar el pa", Date.new(2027, 12, 10), @anna, "Set barres", nil, nil], task.values_at(:name, :due_on, :responsible, :details, :done_at, :done_by)
    assert_equal 1, original.tasks.count
  end

  test "a copy takes what the manual says now, and what only last year's had" do
    last = dinner_on("2027-01-20T18:00")
    last.tasks.create! name: "Portar la guitarra", due_on: "2027-01-20"
    last.budget_lines.create! name: "Flors", price: 500
    last.budget_lines.find_by!(name: "Menjar").update! price: 1
    manual_tasks(:cook).update! name: "Fer dos brous", days_before: 2
    manual_tasks(:thank).destroy!
    copy = last.reload.duplicate(by: @anna, starts_at: "2027-12-12T18:00")

    assert_equal({"Reservar la sala" => "2027-09-13", "Fer dos brous" => "2027-12-10", "Portar la guitarra" => "2027-12-12"}, days_of(copy.tasks))
    assert_equal({"Lloguer de la sala" => 20_000, "Menjar" => 60_000, "Flors" => 500}, copy.budget_lines.to_h { [it.name, it.planned] })
  end

  test "a copy on a day that has passed takes no manual, and keeps the tasks of the original" do
    original = dinner_on("2027-01-20T18:00")
    copy = original.reload.duplicate(by: @anna, starts_at: "2026-12-12T18:00")
    assert_equal ["Donar les gràcies", "Fer el brou", "Reservar la sala"], copy.tasks.map(&:name).sort
  end

  test "a copy keeps the tasks that came from the manual of another series" do
    dinner = dinner_on("2027-02-20T18:00")
    dinner.update! series: Series.create!(name: "Festa de prova", manual: Manual.new)
    manual_tasks(:cook).destroy!
    copy = dinner.reload.duplicate(by: @anna, starts_at: "2027-12-12T18:00")
    assert_equal ["Donar les gràcies", "Fer el brou", "Reservar la sala"], copy.tasks.map(&:name).sort
  end

  test "the last activity of a series is the latest one that was not cancelled" do
    [["2025-12-12T18:00", false], ["2026-12-12T18:00", false], ["2027-12-12T18:00", true]].each { |day, cancelled| dinner_on(day).then { it.cancel(by: @anna) if cancelled } }
    assert_equal Date.new(2026, 12, 12), series(:winter_dinner).last_activity.starts_at.to_date
  end

  test "a task that has the same name and day in the manual is not doubled in a copy" do
    last = dinner_on("2026-12-12T18:00")
    last.tasks.create! name: "fer el BROU", due_on: "2026-12-11"
    last.tasks.create! name: "Fer el brou", due_on: "2026-12-10"
    copy = last.reload.duplicate(by: @anna, starts_at: "2027-12-12T18:00")

    assert_equal %w[2027-12-10 2027-12-11], copy.tasks.select { Contact.fold(it.name) == "fer el brou" }.map { it.due_on.iso8601 }.sort
  end

  test "a manual begins with what the last activity had, and asked for twice it is one" do
    activity = activities(:chestnuts)
    activity.shopping_items.create! name: "Castanyes", quantity: 5
    manual = Manual.of(series(:chestnut_party))

    assert_equal [["Comprar les castanyes", 2, @anna]], manual.manual_tasks.reload.map { [it.name, it.days_before, it.responsible] }
    assert_equal [["Castanyes", 4_500]], manual.budget_lines.map { [it.name, it.planned] }
    assert_equal ["Castanyes"], manual.shopping_items.map(&:name)
    assert_equal manual, Manual.of(series(:chestnut_party))
    assert_equal 1, manual.manual_tasks.count
    assert_equal manual.manual_tasks.sole.id, tasks(:buy_chestnuts).reload.manual_task_id
  end

  test "each one takes what it has not, once" do
    dinner = dinner_on("2027-12-12T18:00")
    dinner.tasks.create! name: "Portar la guitarra", due_on: "2027-12-12"
    dinner.budget_lines.create! name: "Flors"
    2.times { @manual.reload.take @manual.lacking(dinner.reload) }
    assert_equal [["Portar la guitarra", 0]], @manual.manual_tasks.where(name: "Portar la guitarra").map { [it.name, it.days_before] }
    assert_equal %w[Flors Lloguer\ de\ la\ sala Menjar], @manual.budget_lines.reload.map(&:name).sort

    @manual.manual_tasks.create! name: "Comprar espelmes", days_before: 3
    2.times { dinner.reload.take dinner.lacking(@manual.reload) }
    assert_equal [Date.new(2027, 12, 9)], dinner.tasks.where(name: "Comprar espelmes").map(&:due_on)
    assert_equal 5, dinner.tasks.count
    assert_empty dinner.reload.lacking(@manual) + @manual.lacking(dinner)
  end

  test "a task that changed its name in the activity is still that of the manual" do
    dinner = dinner_on("2027-12-12T18:00")
    dinner.tasks.find_by!(name: "Fer el brou").update! name: "Fer un brou vegetal"
    assert_empty dinner.reload.lacking(@manual)
  end

  test "a manual that was deleted can be written again with the same tasks" do
    dinner_on("2027-12-12T18:00")
    @manual.destroy!
    assert_equal 3, Manual.of(series(:winter_dinner).reload).manual_tasks.count
  end

  test "a name is only once in the budget of the same activity" do
    line = @manual.budget_lines.new(name: " LLOGUER de la  sala")
    assert_not line.save
    assert line.errors.of_kind?(:name, :taken)
    assert activities(:chestnuts).budget_lines.create(name: "Lloguer de la sala").persisted?
    assert budget_lines(:hall).update(price: 1)
  end

  test "the quantity follows the people, upwards" do
    pasta, mop = shopping_items(:pasta, :mop)
    assert_equal [1.5, 3, 1.6, nil], [40, 80, 41, nil].map { pasta.quantity_for(it) }
    assert_nil mop.quantity_for(80)
    assert_equal 9, ShoppingItem.new(quantity: 7, people: 60).quantity_for(70)
    assert_not pasta.update(quantity: nil)
  end

  test "the people of an activity are its places, and then those who come" do
    activity = activities(:chestnuts)
    assert_equal 25, activity.people_expected
    booking = Booking.new(activity:, name: "Persona Prova", email_address: "persona@example.com", language: "ca", attendees_attributes: [{category: "adult"}, {category: "infant"}])
    assert booking.take_places
    assert_equal 25, activity.people_expected
    travel_to activity.sign_up_closes_at
    assert_equal 2, activity.people_expected
    assert_nil dinner_on("2127-12-12T18:00").people_expected
  end

  test "a file writes a manual, and a second time it adds only what is new" do
    added = load_file
    manual = Manual.find_by!(series: Series.find_by!(name: "Festa de prova"))

    assert_equal({"tasks" => 2, "budget" => 1, "shopping" => 1, "suppliers" => 1, "mails" => 1}, added)
    assert_equal [["Avisar", 30, "Voluntaris"], ["Avisar", 1, nil]], manual.manual_tasks.map { it.values_at(:name, :days_before, :role) }
    assert_equal [20_000, 5, "Sigues puntual.\n"], [manual.budget_lines.sole.price, manual.shopping_items.sole.quantity, manual.mail_texts.sole.body_ca + "\n"]
    assert_equal "Hi fa fred.", manual.notes

    manual.budget_lines.sole.update! price: 1
    manual.update! notes: "Corregit"
    assert_equal [0], load_file.values.uniq
    assert_equal [1, "Corregit"], [manual.budget_lines.reload.sole.price, manual.reload.notes]
    assert_equal({"tasks" => 1, "budget" => 0, "shopping" => 0, "suppliers" => 0, "mails" => 0}, load_file(tasks: [{name: "Escombrar", days_before: 0}]))
  end

  test "what a file says twice is written once" do
    added = load_file(tasks: [{name: "Avisar", days_before: 30}, {name: "avisar", days_before: 30}], budget: [{name: "Local"}, {name: "Local"}])
    assert_equal [1, 1], added.values_at("tasks", "budget")
  end

  test "a file with a list or a field that nobody knows writes nothing" do
    assert_raises(ArgumentError) { load_file(taks: []) }
    assert_no_difference -> { Series.count } do
      assert_raises(ActiveModel::UnknownAttributeError) { load_file(series: "Una altra", tasks: [{name: "A", days: 3}]) }
    end
  end

  private

  EXAMPLE = {
    series: "Festa de prova", notes: "Hi fa fred.", tasks: [{name: "Avisar", days_before: 30, role: "Voluntaris"}, {name: "Avisar", days_before: 1}], budget: [{name: "Local", price: 20_000}],
    shopping: [{name: "Castanyes", quantity: 5, unit: "kg", people: 40}], suppliers: [{name: "Fruiteria de prova"}], mails: [{name: "Recordatori", days_before: 3, body_ca: "Sigues puntual."}]
  }

  def load_file(**changes)
    Tempfile.create("manual.yml") do |file|
      file.write EXAMPLE.merge(changes).deep_stringify_keys.to_yaml
      file.flush
      return Manual::FileLoader.new(file.path).load
    end
  end
end
