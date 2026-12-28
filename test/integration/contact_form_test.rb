require "test_helper"
require "support/guarded_forms"
require "support/rate_limits"

class ContactFormTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include GuardedForms
  include RateLimits

  TYPED = {given_name: "Núria", family_name: "Inventada", email_address: "ＮＵＲＩＡ@example.com", body: "Bon dia!\r\n\r\nVull ser voluntària."}
  FRAME = {"Turbo-Frame" => "contact_message"}

  setup { Conversation.destroy_all }

  test "the page has the words of the site and the form in a frame, in both languages" do
    FirstContent.create

    {"" => ["Contacta amb el Casal", /Assessorar-te sobre visats/], "/ja" => ["カザルに連絡する", /ビザに関するアドバイス/]}.each do |language, (title, words)|
      get "#{language}/contacte"
      assert_response :success
      assert_match(/s-maxage/, response.headers["cache-control"])
      assert_select "h1", title
      assert_select "article li", words
      assert_select "turbo-frame#contact_message[src='#{language}/contacte/missatge'] a[href='#{language}/contacte/missatge']"
      assert_select "header a[href='#{language}/contacte']"
    end
  end

  test "the editor of the page says why it cannot be hidden" do
    FirstContent.create
    sign_in members(:anna)
    get gestio_page_text_path(Page.contact.sole, "ca")
    assert_select "main p", /És la pàgina de contacte/
  end

  test "the form has the fields of the site and the box, which is empty" do
    {"" => ["Nom", "Cognom(s)", "e-mail", "Missatge"], "/ja" => %w[名前 姓 メールアドレス メッセージ]}.each do |language, labels|
      get "#{language}/contacte/missatge", headers: FRAME
      assert_equal labels, css_select("turbo-frame#contact_message label").map(&:text)
      assert_select "input[type=checkbox][required]:not([checked])", 1
      assert_select "form[action='#{language}/contacte/missatge']"
    end
  end

  test "a message opens a conversation, with the consent of whoever wrote" do
    get new_contact_message_path(locale: "ja")
    perform_enqueued_jobs { send_form locale: "ja" }
    assert_redirected_to contact_message_sent_path(locale: "ja")

    conversation = Conversation.sole
    assert_equal ["Núria Inventada", "nuria@example.com", "ja", "waiting"], [conversation.name, conversation.email_address, conversation.language, conversation.state]
    assert_equal "Bon dia!\n\nVull ser voluntària.", conversation.messages.sole.body
    assert_equal ["Núria Inventada", "ja", ["contact"]], conversation.contact.then { [it.name, it.language, it.consents.map(&:form)] }
    assert_empty ContactMessage.all
    assert_empty ActionMailer::Base.deliveries
  end

  test "a Japanese name begins with the family" do
    get new_contact_message_path(locale: "ja")
    perform_enqueued_jobs { send_form locale: "ja", given_name: "花子", family_name: "見本" }
    assert_equal "見本 花子", Conversation.sole.name
  end

  test "while the inbox is off the message goes by mail to the board, and an answer to whoever wrote" do
    parts(:inbox).switch_off
    allow_board_mail do
      get new_contact_message_path(locale: "ja")
      perform_enqueued_jobs { send_form locale: "ja" }
    end

    mail = ActionMailer::Base.deliveries.sole
    assert_equal [["info@casal.tokyo"], ["nuria@example.com"], "Missatge del formulari de contacte"], [mail.to, mail.reply_to, mail.subject]
    assert_match(/Núria Inventada \(nuria@example.com\) ha escrit.*Vull ser voluntària\./m, mail.body.decoded.force_encoding("UTF-8"))
    assert_empty Conversation.all
    assert_empty ContactMessage.all
  end

  test "a message whose mail cannot leave is kept, and goes into the inbox once that is on" do
    parts(:inbox).switch_off
    get new_contact_message_path
    perform_enqueued_jobs { send_form }
    assert_empty ActionMailer::Base.deliveries
    assert_equal ["Un missatge del formulari de contacte", "Núria Inventada"], [Incident.unsolved.sole.label, ContactMessage.sole.name]

    parts(:inbox).switch_on
    perform_enqueued_jobs { Incident.unsolved.sole.try_again }
    assert_equal "Núria Inventada", Conversation.sole.name
    assert_empty ContactMessage.all
    assert_empty Incident.unsolved
  end

  test "with its box empty, or with a text that has changed since, nothing is sent and it says why" do
    get new_contact_message_path
    [nil, "", "#{editions(:data_abroad_ca).id} none", {data_abroad: "1"}].each do |consent|
      assert_no_difference [-> { ContactMessage.count }, -> { Contact.count }, -> { Identity.count }, -> { Consent.count }] do
        perform_enqueued_jobs { send_form consent: }
      end
      assert_response :unprocessable_content
      assert_select "[role=alert] li", /marquis la casella/
      assert_select "textarea", /Vull ser voluntària/
      assert_select "input[value='Núria']"
      get css_select("header a[hreflang=ja]").first["href"]
      assert_select "form[action='/ja/contacte/missatge']"
    end
    assert_empty Conversation.all
  end

  test "the longest names fit, also for an address that is new" do
    get new_contact_message_path
    perform_enqueued_jobs { send_form given_name: "N" * 49, family_name: "I" * 49 }
    assert_equal 99, Conversation.sole.contact.name.size
    send_form given_name: "N" * 50
    assert_response :unprocessable_content
  end

  test "the links of the text open beside the form, which keeps what was typed" do
    get new_contact_message_path
    assert_select "[id^=consent-text] a[href]:not([target=_blank])", 0
    assert_select "[id^=consent-text] a[target=_blank]"
  end

  test "a message that cannot get into the inbox is kept, and leaves no half conversation" do
    get new_contact_message_path
    ActiveRecord::Base.connection.execute "CREATE TRIGGER refuse_messages BEFORE INSERT ON messages BEGIN SELECT RAISE(ABORT, 'refused'); END"
    perform_enqueued_jobs(only: CarryOutJob) { send_form }
    assert_empty Conversation.all
    assert ContactMessage.sole.pending?
  end

  test "a message that could never leave goes three years later" do
    parts(:inbox).switch_off
    get new_contact_message_path
    perform_enqueued_jobs { send_form }

    travel 3.years - 1.day
    RetentionJob.perform_now
    assert_equal 1, ContactMessage.count
    travel 2.days
    RetentionJob.perform_now
    assert_empty ContactMessage.all
  end

  test "nothing is sent when something is missing" do
    get new_contact_message_path
    {given_name: " ", family_name: "", email_address: "nuria", body: "\n"}.each do |field, wrong|
      assert_no_difference(-> { Contact.count }) { send_form field => wrong }
      assert_response :unprocessable_content
      assert_select "[role=alert] li", 1
    end
    assert_empty ContactMessage.all
  end

  test "whoever is known only by the address changes nothing of that contact" do
    get new_contact_message_path
    perform_enqueued_jobs { send_form email_address: "merce@example.com" }
    assert_equal ["Mercè Prova", "Núria Inventada"], [contacts(:merce).name, contacts(:merce).conversations.sole.name]
    assert_equal [false], contacts(:merce).consents.where(form: "contact").map(&:proven)

    sign_in identities(:merce)
    get new_contact_message_path
    assert_select "input[type=checkbox]", 1
  end

  test "somebody signed in who has accepted it is not asked again" do
    sign_in identities(:merce)
    get new_contact_message_path
    assert_select "input[type=checkbox]", 1
    assert_select "input[value='merce@example.com']"
    perform_enqueued_jobs { send_form email_address: "merce@example.com" }

    get new_contact_message_path
    assert_select "input[type=checkbox]", 0
    perform_enqueued_jobs { send_form consent: nil, email_address: "altra@example.com" }
    assert_response :see_other
    assert_equal %w[altra@example.com merce@example.com], contacts(:merce).conversations.map(&:email_address).sort
  end

  test "while the board has not published the text, the form says where to write" do
    editions(:data_abroad_ca, :data_abroad_ja).each { it.update_columns state: "archived" }
    get new_contact_message_path, headers: FRAME
    assert_select "form", 0
    assert_select "turbo-frame#contact_message a[href='mailto:info@casal.tokyo']"
    assert_no_difference(-> { ContactMessage.count }) { post_guarded contact_message_path, {contact_message: TYPED} }
    assert_response :unprocessable_content
  end

  test "a program is refused, and so is the twenty-first in a minute" do
    get new_contact_message_path
    assert_no_difference(-> { ContactMessage.count }) { send_form answer: nil }
    assert_select "[role=alert]", /comprovar que ho enviï una persona/

    with_rate_limits do
      21.times { send_form }
      assert_equal 20, ContactMessage.count
    end
  end

  test "the log has nothing of what was written" do
    log = StringIO.new
    logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(log, level: :debug))
    Rails.logger.broadcast_to logger
    get new_contact_message_path
    perform_enqueued_jobs { send_form }
    assert_includes log.string, "ContactMessagesController#create"
    ["voluntària", "Núria", "Inventada"].each { assert_not_includes log.string, it }
  ensure
    Rails.logger.stop_broadcasting_to logger
  end

  private

  def send_form(locale: nil, consent: :accepted, answer: GuardedForms::PERSON, **changes)
    consent = Consent.read_in(Consent.missing(:data_abroad, language: locale || "ca")) if consent == :accepted
    post_guarded contact_message_path(locale:), {contact_message: TYPED.merge(changes), consent:}.compact, answer:
  end

  def allow_board_mail
    before = Rails.configuration.x.mail_allow_list
    Rails.configuration.x.mail_allow_list = ["info@casal.tokyo"]
    yield
  ensure
    Rails.configuration.x.mail_allow_list = before
  end
end
