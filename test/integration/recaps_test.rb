require "test_helper"
require "support/sample_bookings"
require "support/sample_plans"

class RecapsTest < ActionDispatch::IntegrationTest
  include SampleBookings
  include SamplePlans

  REPORT = "Vam sopar plegats i vam cantar. " * 13

  setup do
    travel_to Time.zone.local(2026, 12, 14, 9)
    sign_in @anna = members(:anna)
    @dinner = dinner_on("2026-12-12T18:00", announced_at: Time.zone.local(2026, 10, 1))
  end

  test "the task leads to the form, and saving it ends the task" do
    Recap.ask_for_missing
    get gestio_tasks_path
    assert_select "main li", /Explica com ha anat: Sopar d'hivern/
    get css_select("main li a").find { it.text == "Escriu-ho" }["href"]
    assert_select "h2", "Com ha anat"
    assert_select "nav a[aria-current=page]", "Com ha anat"

    save_recap report: "Massa curt"
    assert_response :unprocessable_content
    assert_select "#recap_report_errors", /entre 400 i 3\.000 caràcters, i en té 10/
    assert_select "textarea", /Massa curt/
    assert_select "fieldset", /Quanta gent hi va haver/
    assert_select "fieldset", {text: /tenien plaça/, count: 0}

    save_recap next_time: "Comprar més torró"
    assert_redirected_to gestio_activity_recap_path(@dinner)
    assert_equal [14, "Comprar més torró"], @dinner.reload_recap.then { [it.adults, it.next_time] }
    assert_predicate @dinner.tasks.where(kind: "recap").sole, :done?
    get gestio_activity_tasks_path(@dinner)
    assert_select "main li", /Explica com ha anat/
    assert_select "main li a", {text: "Escriu-ho", count: 0}
  end

  test "what to change is in the manual the next year, and in the activity of that year" do
    save_recap
    get gestio_manual_path(manuals(:winter_dinner))
    assert_select "#lessons", 0
    save_recap settings_read: @dinner.reload_recap.settings_read, next_time: "Comprar més torró"
    get gestio_manual_path(manuals(:winter_dinner))
    assert_select "#lessons li", /12 de desembre de 2026\s+Comprar més torró/
    get gestio_activity_manual_path(@dinner)
    assert_select "h1", "Sopar d'hivern"
    assert_select "#lessons", 0

    next_one = @dinner.reload.duplicate(by: @anna, starts_at: "2027-12-11T18:00")
    get gestio_activity_manual_path(next_one)
    assert_select "#lessons li", /Comprar més torró/
    assert_nil next_one.recap
  end

  test "somebody else who wrote it meanwhile is not written over" do
    Recap.create! activity: @dinner, adults: 1, minors: 0, infants: 0, report: REPORT
    save_recap
    assert_response :unprocessable_content
    assert_select "form [role=alert]", /Adults:\s+1/
    assert_equal 1, @dinner.reload_recap.adults
    save_recap(settings_read:)
    assert_equal 14, @dinner.reload_recap.adults
  end

  test "a post begins with it, and then the page leads to that post" do
    get gestio_activity_recap_path(@dinner)
    assert_select "#post", 0
    save_recap
    follow_redirect!
    post css_select("#post form").sole["action"]
    assert_redirected_to gestio_post_text_path(Post.last, "ca")
    get gestio_activity_recap_path(@dinner)
    assert_select "#post a[href='#{gestio_post_text_path(Post.last, "ca")}']", "Obre la notícia: Sopar d'hivern"
  end

  test "an activity that has not finished, or was cancelled, has no form" do
    coming = dinner_on("2027-12-11T18:00")
    get gestio_activity_recap_path(coming)
    assert_select "main p", /encara no s'ha acabat/
    assert_select "main form", 0
    assert_select "main nav a", {text: "Com ha anat", count: 0}
    coming.cancel by: @anna
    get gestio_activity_recap_path(coming)
    assert_select "main p", /es va anul·lar/
  end

  test "the numbers of those who had a place are there, and the page says where they come from" do
    chestnuts = activities(:chestnuts)
    travel_to chestnuts.sign_up_opens_at + 1.hour
    held adults: 2, minors: 1
    travel_to chestnuts.ends_at + 1.hour
    sign_in @anna
    get gestio_activity_recap_path(chestnuts)
    assert_select "input[name='recap[adults]'][value='2']"
    assert_select "fieldset", /tenien plaça/
  end

  test "what was written is still found when the activity is put off afterwards" do
    save_recap
    @dinner.update! starts_at: 1.month.from_now, ends_at: 1.month.from_now + 3.hours
    get gestio_activity_tasks_path(@dinner)
    assert_select "main nav a", "Com ha anat"
  end

  test "the log does not have what was written" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal "[FILTERED]", filter.filter({"recap" => {"report" => "x"}})["recap"]
  end

  private

  def save_recap(settings_read: nil, **fields)
    patch gestio_activity_recap_path(@dinner), params: {settings_read:, recap: {adults: "14", minors: "3", infants: "0", report: REPORT, next_time: "", **fields}}
  end

  def settings_read = css_select("form input[name=settings_read]").sole["value"]
end
