require "test_helper"
require "support/guarded_forms"
require "support/rate_limits"

class ClassRequestsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include GuardedForms
  include RateLimits

  setup do
    LegalText.write_missing
    Conversation.destroy_all
  end

  test "somebody asks for classes in either language, and the board finds it" do
    {"" => "Hem rebut la teva petició", "/ja" => "お申し込みを受け付けました"}.each do |language, title|
      ask language:, email_address: "nova#{language.delete "/"}@example.com"
      assert_redirected_to "#{language}/classes-de-catala/peticio"
      follow_redirect!
      assert_select "h1", title
    end

    japanese = Conversation.find_by!(email_address: "novaja@example.com")
    assert_equal ["Nora Prova", "ja", "waiting", "カタルーニャ語レッスンのお申し込み"], [japanese.name, japanese.contact.language, japanese.state, japanese.subject]
    assert_equal ["class_request"], japanese.contact.consents.map(&:form)
    catalan = Conversation.find_by!(email_address: "nova@example.com")
    assert_equal ["Quina classe vols fer: Particular", "Nivell de català: A2", "Quins dies i hores et van bé: Dimarts a la tarda", "Telèfon: 090-0000-0000"], catalan.messages.sole.body.lines(chomp: true)
    assert_equal 2, BoardNotice.where(kind: "message", subject: [catalan, japanese]).count
    assert_empty ContactMessage.all

    sign_in members(:anna)
    get gestio_conversation_path(catalan)
    assert_select "a[href=?]", new_gestio_lesson_pack_path(contact_id: catalan.contact), text: "Prepara-li un paquet de classes"
  end

  test "while the inbox is off a request goes to the board by mail, with its subject" do
    parts(:inbox).switch_off
    before, Rails.configuration.x.mail_allow_list = Rails.configuration.x.mail_allow_list, ["info@casal.tokyo"]
    ask
    assert_equal ["Petició de classes de català", ["nora@example.com"]], ActionMailer::Base.deliveries.sole.then { [it.subject, it.reply_to] }
  ensure
    Rails.configuration.x.mail_allow_list = before
  end

  test "what is missing or not in the lists is refused with its name, and nothing is kept" do
    {level: "z9", kind: "", times: " ", phone: "no", family_name: "", email_address: "nora"}.each do |field, wrong|
      assert_no_difference(%w[ContactMessage.count Contact.count Conversation.count]) { ask field => wrong }
      assert_response :unprocessable_content
      assert_select "[role=alert] li", 1, field.to_s
    end
  end

  test "the form has one empty box, with only the first sentence, and nothing is kept without it" do
    get new_class_request_path
    assert_select "input[type=checkbox]", 1
    assert_select "input[type=checkbox][checked]", 0
    assert_select "#consent-text > div", 1

    assert_no_difference %w[ContactMessage.count Conversation.count Contact.count Consent.count] do
      ask consent: nil
      assert_response :unprocessable_content
      assert_select "[role=alert]", /marquis la casella/
      assert_select "input[value='Nora']"
    end
  end

  test "an address that somebody types changes nothing of its owner, and its consent never answers for them" do
    ask email_address: "elna@example.com", given_name: "Algú"

    request = Conversation.sole
    assert_equal ["Elna Prova", [false]], [contacts(:elna).reload.name, request.contact.consents.map(&:proven)]
  end

  test "somebody signed in finds their data, and is not asked again for what they accepted" do
    sign_in identities(:elna)
    get new_class_request_path
    assert_select "input[value='elna@example.com']"
    ask
    assert_equal [contacts(:elna), [true]], Conversation.sole.then { [it.contact, it.contact.consents.map(&:proven)] }

    get new_class_request_path
    assert_select "input[type=checkbox]", 0
  end

  test "while a text is not published the form gives an address, and refuses what is sent" do
    LegalText.of("data_abroad").live_editions.each(&:withdraw)
    get new_class_request_path
    assert_select "form", 0
    assert_select "a[href='mailto:info@casal.tokyo']"

    assert_no_difference(%w[ContactMessage.count Contact.count Conversation.count]) { ask consent: "x" }
    assert_response :unprocessable_content
    assert_select "form", 0
    assert_select "a[href='mailto:info@casal.tokyo']"
  end

  test "the sixth in an hour for one address is refused" do
    with_rate_limits do
      6.times { |number| ask place: "192.0.2.#{number}" }
    end

    assert_redirected_to new_class_request_path
    assert_equal 5, Conversation.where(email_address: "nora@example.com").count
  end

  test "those who forget their address are told so, however many they are" do
    with_rate_limits do
      6.times { |number| ask email_address: "", place: "192.0.2.#{number}" }
    end

    assert_response :unprocessable_content
  end

  test "the page of the classes shows the packs on sale and calls the form, only while the part is on" do
    pack_offers(:group_10).update! on_sale: false
    get "/qui-som"
    assert_select "main li h3", "Paquet de 5 classes particulars"
    assert_select "main", /5 setmanes de validesa.*20\.000 ¥/m
    assert_select "main", {text: /Paquet de 10 classes en grup/, count: 0}
    assert_select "turbo-frame#class_request[loading=lazy][src='/classes-de-catala/peticio/formulari'] a[href='/classes-de-catala/peticio/formulari']"

    parts(:classes).switch_off
    get "/qui-som"
    assert_response :success
    assert_select "turbo-frame#class_request", 0
    assert_select "main", {text: /classes particulars/, count: 0}
    get "/classes-de-catala/peticio/formulari"
    assert_response :not_found
  end

  private

  def ask(language: "", consent: :read, place: nil, **typed)
    get "#{language}/classes-de-catala/peticio/formulari"
    consent = css_select("input[name=consent]").first&.[]("value") if consent == :read
    perform_enqueued_jobs { post_guarded "#{language}/classes-de-catala/peticio", {consent:, class_request: {given_name: "Nora", family_name: "Prova", phone: "090-0000-0000", email_address: "nora@example.com", level: "a2", kind: "private", times: "Dimarts a la tarda", **typed}}.compact, place: }
  end
end
