require "test_helper"

class ManualSourcesTest < ActionDispatch::IntegrationTest
  LINK = "https://docs.google.com/spreadsheets/d/1AbCdEfGhIjKl/edit"

  setup do
    sign_in members(:anna)
    @manual = manuals(:winter_dinner)
  end

  test "from the link of a file to the manual, and each step shows what comes next" do
    get gestio_manual_path(@manual)
    assert_select "#link-help", /plataforma@example\.com/
    post gestio_manual_sources_path(@manual), params: {manual_source: {link: LINK}}
    page = gestio_manual_source_path(@manual, source = ManualSource.order(:created_at).last)
    assert_redirected_to page
    get page
    assert_select "[data-stage=reading] [data-controller=wait][data-wait-url-value='#{waiting = gestio_manual_source_stage_path(@manual, source)}']"
    get waiting, as: :turbo_stream
    assert_response :no_content

    perform_enqueued_jobs
    get waiting, as: :turbo_stream
    assert_select "turbo-stream[action=refresh]"
    get page
    assert_select "input[name='tabs[]']", 2
    assert_select "input[name='tabs[]'][checked]", 0
    assert_select "li", /Inscripcions/

    post gestio_manual_source_selection_path(@manual, source)
    assert_equal "Marca almenys una pestanya.", flash[:alert]
    perform_enqueued_jobs { post gestio_manual_source_selection_path(@manual, source), params: {tabs: ["0"]} }
    get page
    assert_select "textarea", /Reservar el parc/
    assert_select "body", {text: /Persona Inventada/, count: 0}

    post gestio_manual_source_question_path(@manual, source), params: {manual_source: {text: ""}}
    assert_response :unprocessable_content
    assert_select "#text-errors", /./
    perform_enqueued_jobs { post gestio_manual_source_question_path(@manual, source), params: {manual_source: {text: "Reservar el parc"}} }
    get page
    assert_select "input[name='pieces[]'][checked]", 6
    assert_select "li label", /Comprar castanyes · 7 dies abans\s*Voluntaris/
    assert_select "details", /Reservar el parc/

    post gestio_manual_source_acceptance_path(@manual, source), params: {pieces: ["tasks-1"]}
    assert_redirected_to gestio_manual_path(@manual)
    follow_redirect!
    assert_select "#manual_tasks li", /Comprar castanyes/
    assert_select "#manual_tasks li", {text: /Reservar el parc/, count: 0}
    get page
    assert_response :not_found
  end

  test "a link of something else says what to copy, and a file that is not shared says with whom" do
    post gestio_manual_sources_path(@manual), params: {manual_source: {link: "https://example.com"}}
    assert_match(/no és d'un full de càlcul/, flash[:alert])

    Fake::GoogleTabsGateway.fail_with ApplicationGateway::Refused.because(:google_not_shared)
    perform_enqueued_jobs { post gestio_manual_sources_path(@manual), params: {manual_source: {link: LINK}} }
    get response.location
    assert_select "[data-stage=failed]", /no està compartit.*plataforma@example\.com/m
    Fake::GoogleTabsGateway.fail_with nil
    perform_enqueued_jobs { post css_select("[data-stage=failed] form").sole["action"] }
    follow_redirect!
    assert_select "[data-stage=tabs]"

    delete gestio_manual_source_path(@manual, ManualSource.order(:created_at).last)
    assert_redirected_to gestio_manual_path(@manual)
    assert_equal [manual_sources(:kitchen_sheet)], ManualSource.all.to_a
  end

  test "without the keys the manual says nothing of files" do
    on_the_server { get gestio_manual_path(@manual) }
    assert_select "#manual_tasks"
    assert_select "#sources", 0
  end

  test "the text of a file does not reach the log" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    assert_equal "[FILTERED]", filter.filter({"manual_source" => {"text" => "x"}})["manual_source"]
  end
end
