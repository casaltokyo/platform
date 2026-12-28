require "test_helper"
require "support/sample_bookings"
require "support/sample_pages"

# The ways out of the workspace that the data of a child must not find: the assistant, the log, an incident,
# an error report, the subject of a mail, and the copies at the edge.
class SensitiveDataTest < ActionDispatch::IntegrationTest
  include SampleBookings
  include SamplePages

  SECRETS = ["Pau Inventat", "Cacauets", "2021-02-28", "Nil Inventat", "Ametlles", "2022-03-04"]
  MODELS = [AccessRecord, Attendee, Booking, Booking::Message, Booking::Product, Child, Consent, Contact, ContactMessage, Donation, Donation::Message, Family, Lesson, LessonPack, LessonPack::Message, PastSale, Payment, Payment::Fee, PhotoRefusal, PhotoSender, Refund, RefundRequest, Reimbursement, Subscription, SubscriptionRequest]

  class ChildrenPagesController < Public::BaseController
    def show = render(plain: params[:model].constantize.first.id)
  end

  test "all of them are encrypted or hold no text about a person, and say so by including Sensitive" do
    MODELS.each { assert_includes it, Sensitive }
    assert_equal %i[allergies birth_date name], Child.encrypted_attributes.sort
    assert_equal %i[allergies name], Attendee.encrypted_attributes.sort
    assert_equal %i[name phone], Booking.encrypted_attributes.sort
  end

  test "the assistant refuses the record, its data as fields, and any text written where a child was read" do
    (MODELS - [AccessRecord]).each { assert Assistant.off_limits?(it), it.name }
    assert_raises(ArgumentError) { Assistant.check_plain({child: Child.new}) }

    gateway = OpenRouterGateway.current(part: :expenses)
    question = {kind: :public, name: "translation", instructions: "x", documents: [], structure: nil, longest_answer: 1, fields: {text: "Vindrà #{children(:pau).name}"}}
    error = assert_raises(ArgumentError) { gateway.ask(**question) }
    assert_match(/data of a child was read/, error.message)
    assert_raises(ArgumentError) { Assistant::Translation.new({texts: {title: children(:pau).allergies}, into: "ja"}) }
    assert_empty Fake::OpenRouterGateway.sent
  end

  test "the log has no name, birth date or allergy, whatever the board or the family does with a child" do
    LegalText.write_missing
    sign_in members(:anna)
    family = families(:patufet)

    log = everything_logged do
      get gestio_family_path(family)
      assert_select "h3", "Pau Inventat"
      get edit_gestio_family_child_path(family, children(:pau))
      post gestio_family_children_path(family), params: {child: {name: "Nil Inventat", birth_date: "2022-03-04", allergies: "Ametlles", photos_allowed: ""}}
      patch gestio_family_child_path(family, children(:pau)), params: {child: {name: "", allergies: "Ametlles"}}
      assert_response :unprocessable_content
      sign_in identities(:merce)
      get family_path
      get new_child_path
      post children_path, params: {consent: css_select("input[name=consent]").sole["value"], child: {name: "Nil Inventat Prova", birth_date: "2022-03-04", allergies: "Ametlles"}}
      assert_response :see_other
      get edit_child_path(id: children(:pau))
      patch child_path(id: children(:pau)), params: {consent: css_select("input[name=consent]").first&.[]("value"), settings_read: css_select("input[name=settings_read]").sole["value"], child: {name: "Nil Inventat", birth_date: "2022-03-04", allergies: "Ametlles"}}
      assert_response :see_other
      sign_in members(:anna)
      post gestio_contact_search_path, params: {query: "Nil Inventat"}
      post photo_refusal_path, params: {:photo_refusal => {name: "Nil Inventat", email_address: "nil@example.com"}, "cf-turnstile-response" => Fake::TurnstileGateway::STAND_IN}, headers: {"Origin" => "http://www.example.com"}
    end

    assert_includes log, "Processing by Gestio::Families::ChildrenController#create"
    SECRETS.each { assert_not_includes log, it }
  end

  test "an attendee is hidden from the log too" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    assert_equal({"attendees" => "[FILTERED]", "family_name" => "[FILTERED]", "allergies" => "[FILTERED]"},
      filter.filter({"attendees" => [{"name" => "Nil"}], "family_name" => "x", "allergies" => "x"}))
  end

  test "what a member types about money, codes and guests is hidden from the log" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    %w[guest_notice other_income ticket_code].each { assert_equal({it => "[FILTERED]"}, filter.filter({it => {"note" => "x"}})) }
  end

  test "a text that is written in the workspace is hidden from the log, because it can be the announcement of another group that nobody has approved" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)
    form = {"title" => "x", "blocks" => {"0" => {"body" => "x"}}, "record" => {"organization" => "x"}}

    assert_equal form.transform_values { "[FILTERED]" }, filter.filter(form)
  end

  test "the words of a correction are hidden from the log" do
    filter = ActiveSupport::ParameterFilter.new(Rails.application.config.filter_parameters)

    assert_equal({"correction" => "[FILTERED]"}, filter.filter({"correction" => {"new_words" => "x", "new_meaning" => "x"}}))
  end

  test "an incident and an error report have no data of the child that a piece of work failed on" do
    child = children(:pau)
    failure = assert_raises(NoMethodError) { child.not_a_method }
    quoting = RuntimeError.new("Failed on #{child.inspect}, #{child.name}, #{child.allergies}")

    log = everything_logged do
      [failure, quoting].each { Incident.leave it, key: "child", kind: "mail_job", record: child }
      Rails.error.report RuntimeError.new(quoting.message), handled: false
    end

    assert_includes log, "Unhandled: RuntimeError"
    SECRETS.each { assert_not_includes log + Incident.sole.attributes.to_json, it }
    MODELS.each { |model| assert_equal [:id], model.attributes_for_inspect }
  end

  test "the subject of a mail takes nothing but what is on this list" do
    subjects = I18n.available_locales.flat_map { |locale| subjects_in(I18n.backend.translations(do_init: true).fetch(locale)) }

    assert_operator subjects.size, :>=, 4
    assert_empty subjects.flat_map { it.scan(/%{(\w+)}/) }.flatten.uniq - %w[activity code]
  end

  test "a public page that reads one of them fails, and is not stored" do
    booking.take_places
    Donation.create! amount: 1000, language: "ca", email_address: "nora@example.com"
    ready = [Attendee, Booking, Child, Contact, Donation, Family, PhotoRefusal]

    with_routing do |routes|
      routes.draw { get "people/:model", to: "sensitive_data_test/children_pages#show" }
      ready.each { |model| assert_raises(Sensitive::InPublicPage) { get "/people/#{model.name}" } }
    end
  end

  test "whoever opens a child leaves a record with the time, and a list of families leaves none" do
    sign_in members(:anna)
    family = families(:patufet)
    get gestio_contacts_path
    get gestio_contact_path(contacts(:merce))
    assert_empty AccessRecord.all

    freeze_time
    get gestio_family_path(family)
    assert_equal [["Laia Inventada", "Anna Prova", Time.current, false], ["Pau Inventat", "Anna Prova", Time.current, false]],
      AccessRecord.all.map { [it.child.name, it.who, it.created_at, it.exported] }.sort

    get edit_gestio_family_child_path(family, children(:pau))
    assert_equal [2, 1], children(:pau, :laia).map { it.access_records.count }
    assert_select "#access", 0
    get gestio_family_path(family)
    assert_select "#access li", text: /Anna Prova ha obert les dades de Pau Inventat/, count: 2
  end

  test "changing a child is not recorded as taking the data away" do
    sign_in members(:anna)
    patch gestio_family_child_path(families(:patufet), children(:pau)), params: {settings_read: children(:pau).settings_read, child: {name: "Pau Inventat", photos_allowed: ""}}
    assert_response :see_other

    assert_equal [false], AccessRecord.where(child: children(:pau)).map(&:exported)
  end

  test "a file with children is recorded as such, also for whoever has a personal link" do
    link = PersonalLink.create!(task: "children_list", subject: families(:patufet), person: "Dolors", expires_at: 1.day.from_now, added_by: members(:anna))

    with_children_list do
      get "/children", params: {secret: link.secret}
      assert_equal "Pau Inventat", response.body
    end
    assert_equal [["Dolors", true, nil, link]], AccessRecord.all.map { [it.who, it.exported, it.member, it.personal_link] }
    link.destroy!
    assert_equal "Dolors", AccessRecord.sole.who
  end

  test "a participant who opens a child is recorded by the address that signed in" do
    with_children_list do
      sign_in identities(:carla)
      get "/anybody"
    end
    assert_equal [[nil, identities(:carla), "carla@example.com"]], AccessRecord.all.map { [it.member, it.identity, it.who] }

    identities(:carla).destroy!
    assert_nil AccessRecord.sole.who
  end

  test "nobody who is not known gets the data of a child" do
    with_children_list do
      assert_raises(RecordedAccess::Unknown) { get "/anybody" }
    end
  end

  class ListsController < Open::BaseController
    opened_by_personal_link "children_list", only: :show

    def show = render(plain: Child.find_by!(photos_allowed: true).name)
    def anybody = show
  end

  private

  def with_children_list
    with_routing do |routes|
      routes.draw do
        get "children", to: "sensitive_data_test/lists#show"
        get "anybody", to: "sensitive_data_test/lists#anybody"
      end
      yield
    end
  end

  def everything_logged
    output = StringIO.new
    logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(output, level: :debug))
    Rails.logger.broadcast_to logger
    yield
    output.string
  ensure
    Rails.logger.stop_broadcasting_to logger
  end

  def subjects_in(texts)
    texts.flat_map { |name, value|
      if value.is_a?(Hash)
        subjects_in(value)
      else
        ((name == :subject) ? [value] : [])
      end
    }
  end
end
