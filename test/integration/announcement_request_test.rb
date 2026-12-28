require "test_helper"
require "support/guarded_forms"
require "support/rate_limits"

class AnnouncementRequestTest < ActionDispatch::IntegrationTest
  include GuardedForms
  include RateLimits

  TYPED = {given_name: "Núria", family_name: "Inventada", email_address: "ＮＵＲＩＡ@example.com", organization: "Llibreters  Inventats", title: "Fira del llibre",
           body: "Fem una fira.\r\n\r\nPorta-hi\r\nels amics!", link: "example.com/fira"}
  FRAME = {"Turbo-Frame" => "announcement_request"}

  setup do
    travel_to Time.zone.local(2027, 3, 1, 12)
    Conversation.destroy_all
  end

  test "the form asks for the announcement and for the box, which is empty, in both languages" do
    {"" => ["Nom", "Cognom(s)", "e-mail", "Entitat o grup", "Títol", "Text", "Enllaç (no cal)", "Últim dia"],
     "/ja" => %w[名前 姓 メールアドレス 団体名 タイトル お知らせの内容 リンク（任意） 掲載の最終日]}.each do |language, labels|
      get "#{language}/comunitat/peticio", headers: FRAME
      assert_equal labels, css_select("turbo-frame#announcement_request label").map(&:text)
      assert_select "input[type=checkbox][required]:not([checked])", 1
      assert_select "form[action='#{language}/comunitat/peticio']"
      assert_select "input[type=date][min='2027-03-01'][max='2028-03-01']"
    end
  end

  test "a request is a conversation that waits, with its proposed text attached, and is on no page" do
    get new_announcement_request_path
    send_form
    assert_redirected_to announcement_request_sent_path
    follow_redirect!
    assert_select "[role=status]", /La junta s'ho mirarà i et respondrem/

    conversation = Conversation.sole
    assert_equal ["Núria Inventada", "nuria@example.com", "ca", "waiting", "Fira del llibre"], [conversation.name, conversation.email_address, conversation.language, conversation.state, conversation.subject]
    assert_equal "Entitat o grup: Llibreters Inventats\nEnllaç: https://example.com/fira\nÚltim dia: 5 de març de 2027\n\nFem una fira.\n\nPorta-hi\nels amics!", conversation.messages.sole.body
    assert_equal [["announcement", false]], conversation.contact.consents.map { [it.form, it.proven] }

    announcement = conversation.announcement
    assert_equal ["Llibreters Inventats", "https://example.com/fira", Date.new(2027, 3, 5), nil], announcement.values_at(:organization, :link, :ends_on, :approved_at)
    draft = announcement.editions.sole
    assert_equal ["ca", "draft", "Fira del llibre", "<p>Fem una fira.</p><p>Porta-hi<br>els amics!</p>"], [draft.language, draft.state, draft.title, draft.blocks.sole.html.squish]
    get announcements_path
    assert_no_match(/Fira del llibre/, response.body)
    assert_empty ActionMailer::Base.deliveries
  end

  test "one in Japanese has its text in Japanese, and the message too" do
    get new_announcement_request_path(locale: "ja")
    send_form locale: "ja", given_name: "花子", family_name: "見本", link: ""
    assert_redirected_to announcement_request_sent_path(locale: "ja")

    assert_equal ["見本 花子", "ja"], Conversation.sole.then { [it.name, it.language] }
    assert_match(/\A団体名：Llibreters Inventats\n掲載の最終日：2027年3月5日/, Conversation.sole.messages.sole.body)
    assert_equal ["ja"], Conversation.sole.announcement.editions.map(&:language)
    assert_nil Conversation.sole.announcement.link
  end

  test "what an invented contact sends has the mark of invented data" do
    contacts(:merce).update! test_data: true
    get new_announcement_request_path
    send_form email_address: "merce@example.com"
    assert_equal [true, true], Conversation.sole.then { [it.test_data, it.announcement.test_data] }
  end

  test "what looks like HTML is text" do
    get new_announcement_request_path
    send_form title: "<b>Fira</b>", body: "<script>alert(1)</script>\n<a href='https://example.org'>Clica</a>"

    draft = Conversation.sole.announcement.editions.sole
    assert_equal "<b>Fira</b>", draft.title
    fragment = Nokogiri::HTML5.fragment(draft.blocks.sole.html)
    assert_equal %w[br p], fragment.css("*").map(&:name).uniq.sort
    assert_includes fragment.text, "<script>alert(1)</script>"

    sign_in members(:anna)
    get gestio_conversation_path(Conversation.sole)
    assert_select "#messages script, #messages b, #messages a[href*='example.org']", 0
  end

  test "nothing is kept when something is missing or cannot be, and what was typed stays" do
    get new_announcement_request_path
    wrong = {given_name: " ", family_name: "", email_address: "nuria", organization: " ", title: "", body: "\n", ends_on: "", link: "javascript:alert(1)"}
    wrong.each do |field, value|
      assert_nothing_kept { send_form field => value }
      assert_response :unprocessable_content
      assert_select "[role=alert] li", 1
    end
    {ends_on: "2027-02-28", link: "https://example.com@example.org", title: "a" * 101, body: "a" * 3_001, organization: "a" * 101}.each { |field, value| assert_nothing_kept { send_form field => value } }

    send_form ends_on: "2028-03-02"
    assert_select "[role=alert] li", "Últim dia és massa lluny: com a màxim, d'aquí a un any"
    assert_select "input[value='Fira del llibre']"
    assert_select "input[type=date][value='2028-03-02']"
    assert_select "textarea", /Porta-hi/
    assert_empty Conversation.all
  end

  test "the longest names fit in a contact" do
    get new_announcement_request_path
    send_form given_name: "n" * SentByVisitor::LONGEST_NAME, family_name: "m" * SentByVisitor::LONGEST_NAME
    assert_redirected_to announcement_request_sent_path
  end

  test "the last day can be today, and a year from now" do
    get new_announcement_request_path
    %w[2027-03-01 2028-03-01].each { send_form ends_on: it }
    assert_equal [Date.new(2027, 3, 1), Date.new(2028, 3, 1)], Announcement.where.not(conversation: nil).order(:ends_on).pluck(:ends_on)
  end

  test "with its box empty, or with a text that has changed since, nothing is kept and it says why" do
    get new_announcement_request_path
    [nil, "", "#{editions(:data_abroad_ca).id} none"].each do |consent|
      assert_nothing_kept { send_form consent: }
      assert_response :unprocessable_content
      assert_select "[role=alert] li", /marquis la casella/
    end
  end

  test "somebody signed in who has accepted it is not asked again, and is answered at the address that was typed" do
    sign_in identities(:merce)
    get new_announcement_request_path
    assert_select "input[value='merce@example.com']"
    send_form email_address: "merce@example.com"

    get new_announcement_request_path
    assert_select "input[type=checkbox]", 0
    send_form consent: nil, email_address: "altra@example.com"
    assert_response :see_other
    assert_equal %w[altra@example.com merce@example.com], contacts(:merce).conversations.map(&:email_address).sort
  end

  test "while nobody could answer, or the text of the box is not published, it says where to write" do
    [-> { parts(:inbox).switch_off }, -> { editions(:data_abroad_ca, :data_abroad_ja).each { it.update_columns state: "archived" } }].each do |happen|
      ActiveRecord::Base.transaction do
        consent = accepted
        happen.call
        get new_announcement_request_path, headers: FRAME
        assert_select "form", 0
        assert_select "turbo-frame#announcement_request a[href='mailto:info@casal.tokyo']"
        assert_nothing_kept { send_form consent: }
        raise ActiveRecord::Rollback
      end
    end
  end

  test "while the part is off, the form is not there" do
    parts(:community_page).switch_off
    %w[/comunitat/peticio /ja/comunitat/peticio /comunitat/peticio/rebuda].each do |path|
      get path
      assert_response :not_found
    end
    assert_nothing_kept { send_form }
    assert_response :not_found
  end

  test "a program is refused, and so is the twenty-first in a minute" do
    get new_announcement_request_path
    assert_nothing_kept { send_form answer: nil }
    assert_select "[role=alert]", /comprovar que ho enviï una persona/

    with_rate_limits do
      21.times { send_form }
      assert_equal 20, Conversation.count
    end
  end

  test "the log has nothing of what was written" do
    log = StringIO.new
    logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(log, level: :info))
    Rails.logger.broadcast_to logger
    get new_announcement_request_path
    send_form
    assert_includes log.string, "AnnouncementRequestsController#create"
    ["Núria", "Inventada", "Fira", "Porta-hi", "Llibreters"].each { assert_not_includes log.string, it }
  ensure
    Rails.logger.stop_broadcasting_to logger
  end

  private

  def accepted(language = "ca") = Consent.read_in(Consent.missing(:data_abroad, language:))

  def send_form(locale: nil, consent: :accepted, answer: GuardedForms::PERSON, **changes)
    consent = accepted(locale || "ca") if consent == :accepted
    post_guarded "#{"/#{locale}" if locale}/comunitat/peticio", {announcement_request: {**TYPED, ends_on: "2027-03-05", **changes}, consent:}.compact, answer:
  end

  def assert_nothing_kept(&) = assert_no_difference([-> { Announcement.count }, -> { Conversation.count }, -> { Contact.count }, -> { Identity.count }, -> { Consent.count }, -> { Edition.count }], &)
end
