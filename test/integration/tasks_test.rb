require "test_helper"
require "support/sample_photos"
require "support/query_count"

class TasksTest < ActionDispatch::IntegrationTest
  include SamplePhotos

  include QueryCount

  setup do
    travel_to Time.zone.local(2126, 10, 31, 12)
    sign_in @anna = members(:anna)
    @bernat = members(:bernat)
    @activity = activities(:chestnuts)
    @task = tasks(:buy_chestnuts)
  end

  test "a task to look at public texts leads to the check of each one that needs it, and to none afterwards" do
    walk = activities(:walk)
    photos(:path).update! picture: upload(draw(60, 40))
    walk.save_draft("ca", seen: walk.newest_edition("ca")&.mark, by: nil, title: "Passejada", blocks: [{kind: "picture", photo_id: photos(:path).id}]).publish(by: nil)
    # The check is of what visitors see, not of a draft that comes after it.
    walk.reload.save_draft "ca", seen: walk.newest_edition("ca").mark, by: nil, title: "Passejada", blocks: []
    PhotoRefusal.create! name: "Dolors Prova", source: "message"
    walk.reload.ask_to_look_at_texts
    get gestio_tasks_path
    link = css_select("a[href*='persones']").sole["href"]
    get link
    assert_select "#photo-check form" do |forms|
      fields = forms.sole.css("input[type=hidden]").group_by { it["name"] }.transform_values { |inputs| inputs.map { it["value"] } }
      post forms.sole["action"], params: {people: fields["people[]"], looked_at: fields["looked_at[]"], edition_id: fields["edition_id"].first}
    end
    get gestio_tasks_path
    assert_select "h3", /Mira qui surt a les fotos/
    assert_select "a[href*='persones']", 0
  end

  test "the tasks of an activity say what is late, what comes and who does it" do
    @activity.tasks.create! name: "Encendre el foc", due_on: "2126-11-01", role: "Voluntaris", details: "A les quatre."
    @activity.tasks.create! name: "Donar les gràcies", due_on: "2126-11-20"
    @activity.tasks.create!(name: "Reservar el parc", due_on: "2126-10-01").finish by: @bernat
    Task.ask("Treu la foto", kind: "photo", about: @activity).finish by: nil
    get gestio_activity_tasks_path(@activity)

    assert_equal ["Fora de termini (1)", "Els propers 7 dies (1)", "Més endavant (1)"], css_select("main section h2").map(&:text)
    assert_select "#late li", /Comprar les castanyes\s+Era per ahir, dc\., 30 d'oct\. · Anna Prova/
    assert_select "#soon li", /Demà, dv\., 1 de nov\. · Voluntaris\s+A les quatre\./
    assert_select "#later li", /D'aquí a 20 dies.* · Ningú/
    assert_select "#done li", /feta per Bernat Prova/
    assert_select "#done li", /Treu la foto.*feta per la plataforma/m
    assert_select "nav [aria-current=page]", /Tasques \(1 fora de termini\)/
  end

  test "one tap marks a task as done from where it was, and another one brings it back" do
    get gestio_activity_tasks_path(@activity)
    button = css_select("#late form").sole
    post button["action"], params: {back: button.at_css("[name=back]")["value"]}
    assert_redirected_to gestio_activity_tasks_path(@activity)
    assert_equal @anna, @task.reload.done_by
    follow_redirect!
    assert_select "[role=status]", "Feta: «Comprar les castanyes»."

    delete css_select("#done form").sole["action"], params: {back: "https://elsewhere.example.com/"}
    assert_redirected_to gestio_tasks_path
    assert_not_predicate @task.reload, :done?
  end

  test "the list of the board shows mine and nobody's, and everybody's on request" do
    others = Task.create!(name: "Trucar al banc", due_on: Date.current, responsible: @bernat)
    free = Task.create!(name: "Comprar segells", due_on: Date.current)
    get gestio_tasks_path
    assert_equal [@task, free].map(&:name), css_select("main li h3").map(&:text)
    assert_select "#late li a[href='#{gestio_activity_tasks_path(@activity)}']", "Castanyada"

    10.times { Task.create!(name: "Feta #{it}", due_on: Date.current).finish by: @bernat }
    Task.create!(name: "Feta per mi", due_on: Date.current).tap { it.update! done_at: 1.day.ago, done_by: @anna }
    get gestio_tasks_path
    assert_equal ["Feta per mi"], css_select("#done li h3").map(&:text)

    get gestio_tasks_path(de: "tothom")
    assert_equal [@task, others, free].map(&:name).sort, css_select("main section li h3").map(&:text).sort

    post gestio_task_assignment_path(free)
    assert_equal @anna, free.reload.responsible
    post gestio_task_assignment_path(others)
    follow_redirect!
    assert_select "[role=alert]", /ja se l'ha quedada/
    assert_equal @bernat, others.reload.responsible
  end

  test "a task is added to an activity or by itself, and one without a name is said" do
    post gestio_activity_tasks_path(@activity), params: {task: {name: "Comprar gots", due_on: "2126-10-31", responsible_id: @bernat.id}}
    assert_redirected_to gestio_activity_tasks_path(@activity)
    assert_equal [1, @bernat], @activity.tasks.find_by!(name: "Comprar gots").values_at(:days_before, :responsible)
    post gestio_activity_tasks_path(@activity), params: {task: {name: " ", due_on: "2126-10-31", responsible_id: ""}}
    assert_response :unprocessable_content
    assert_select "#name-errors [role=alert]"

    post gestio_tasks_path, params: {task: {name: "Comprar segells", due_on: "2126-10-31", responsible_id: @anna.id}}
    assert_redirected_to gestio_tasks_path
    assert_nil Task.last.subject
    post gestio_tasks_path, params: {task: {name: "Sense dia", due_on: "", responsible_id: ""}}
    assert_response :unprocessable_content
    assert_select "#due_on-errors [role=alert]"
  end

  test "a task is changed and deleted" do
    get edit_gestio_task_path(@task)
    patch gestio_task_path(@task), params: {settings_read:, task: {name: "Comprar castanyes i moniatos", due_on: "2126-10-29", responsible_id: @bernat.id, second_responsible_id: @anna.id, role: "", details: "Cinc quilos"}}
    assert_redirected_to gestio_activity_tasks_path(@activity)
    assert_equal ["Comprar castanyes i moniatos", 3, @bernat, @anna, nil, "Cinc quilos"], @task.reload.values_at(:name, :days_before, :responsible, :second_responsible, :role, :details)

    delete gestio_task_path(@task)
    assert_not Task.exists?(@task.id)
  end

  test "what the application asked for keeps its name, and ends only when it is done" do
    task = Task.ask("Treu la foto d'Instagram", kind: "photo", about: @activity)
    get edit_gestio_task_path(task)
    assert_select "input[name='task[name]']", 0
    assert_select "form button", {text: "Esborra", count: 0}
    patch gestio_task_path(task), params: {settings_read:, task: {name: "Res", due_on: "2126-11-02", responsible_id: @bernat.id}}
    assert_equal ["Treu la foto d'Instagram", @bernat], task.reload.values_at(:name, :responsible)
    delete gestio_task_path(task)
    follow_redirect!
    assert_select "[role=alert]", /creada la plataforma/
    assert Task.exists?(task.id)
  end

  test "what was asked for again since cannot be brought back" do
    task = Task.ask("Treu la foto", kind: "photo", about: @activity)
    task.finish by: @anna
    Task.ask("Treu la foto", kind: "photo", about: @activity)
    delete gestio_task_completion_path(task)
    follow_redirect!
    assert_select "[role=alert]", /no es pot desfer/
    assert_predicate task.reload, :done?
  end

  test "the log does not have what somebody wrote in a task, a manual or a piece of them" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    %w[budget_line mail_text manual manual_task shopping_item supplier task].each do |form|
      assert_equal({form => "[FILTERED]"}, filter.filter(form => {"note" => "Truca a la Persona Prova"}))
    end
  end

  test "more tasks need no more queries" do
    create = ->(number) { Task.create!(name: "Tasca #{number}", due_on: Date.current, subject: [activities(:chestnuts), activities(:dinner)][number % 2]) }
    2.times(&create)
    get gestio_tasks_path
    few = queries { get gestio_tasks_path }
    6.times(&create)
    assert_equal few, queries { get gestio_tasks_path }
  end

  test "a participant finds nothing here" do
    reset!
    sign_in identities(:carla)
    [-> { get gestio_tasks_path }, -> { post gestio_task_completion_path(@task) }, -> { get gestio_manuals_path }, -> { get gestio_activity_budget_path(@activity) }].each do |request|
      request.call
      assert_response :not_found
    end
    assert_not_predicate @task.reload, :done?
  end

  private

  def settings_read = css_select("form input[name=settings_read]").sole["value"]
end
