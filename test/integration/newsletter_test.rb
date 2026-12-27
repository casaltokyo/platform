require "test_helper"
require "support/forgery_protection"
require "support/subscribing"
require "support/rate_limits"

class NewsletterTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ForgeryProtection
  include Subscribing
  include RateLimits

  test "a visitor subscribes from the stored home page, and only the press in the mail counts" do
    {"/" => "ca", "/ja" => "ja"}.each do |home, language|
      address = "nova-#{language}@example.com"
      protect_from_forgery { perform_enqueued_jobs { fill_in_box home, address } }
      follow_redirect!
      assert_select "h1", {"ca" => "Mira el correu", "ja" => "メールをご確認ください"}[language]
      assert_nil Identity.find_by(email_address: address)

      get last_link
      assert_select "main p", /#{address}/
      assert_nil Identity.find_by(email_address: address), "opening the link is not enough"

      press_confirmation
      contact = Identity.find_by!(email_address: address).contact
      assert_equal [%w[general], language], [contact.subjects, contact.language]
      assert_equal [editions(:"newsletter_#{language}"), editions(:"privacy_#{language}"), "newsletter"], contact.consents.sole.then { [it.edition, it.policy_edition, it.form] }
      assert_select "h1", {"ca" => "Què vols rebre?", "ja" => "受け取るテーマの選択"}[language]
      assert_select "[role=status]"
    end
  end

  test "the box has the sentence about the data, without a box to tick" do
    get root_path

    assert_select "form[action='/butlleti']" do
      assert_select "div[lang=ca]", "Si us hi apunteu, accepteu la política de privacitat."
      assert_select "input[type=checkbox]", 0
      assert_select "input[name=read][value='#{editions(:newsletter_ca).id} #{editions(:privacy_ca).id}']"
    end
  end

  test "the box is not there while the part is off or its text is not published" do
    parts(:newsletter).switch_off
    get root_path
    assert_select "h1"
    assert_select "form[action='/butlleti']", 0
    get "/butlleti"
    assert_response :not_found

    parts(:newsletter).switch_on
    get root_path
    assert_select "form[action='/butlleti']"

    editions(:privacy_ca, :privacy_ja).each { it.update_columns state: "archived" }
    get root_path
    assert_select "h1"
    assert_select "form[action='/butlleti']", 0
    get "/butlleti"
    assert_response :not_found
  end

  test "a change of the sentence purges the page with the box" do
    get root_path

    assert_includes response.headers["cache-tag"].split(","), "t-lt-#{legal_texts(:newsletter).id.last 12}"
    assert_includes response.headers["cache-tag"].split(","), "t-lt-#{legal_texts(:privacy).id.last 12}"
  end

  test "whoever read another text is shown the one of now" do
    assert_nothing_asked { subscribe "nova@example.com", read: "old" }

    assert_response :unprocessable_content
    assert_select "[role=alert]", /Hem canviat el text de privacitat/
    assert_select "input[name='subscription_request[email_address]'][value='nova@example.com']"
  end

  test "an address that cannot be read is refused, and one in full width is not" do
    assert_nothing_asked { subscribe "nova" }
    assert_response :unprocessable_content
    assert_select "[role=alert] li", "El correu no és vàlid"

    subscribe "ＮＯＶＡ＠example.com"
    assert_equal "nova@example.com", SubscriptionRequest.sole.email_address
  end

  test "the answer and the mail are the same for somebody who is subscribed" do
    contacts(:merce).subscribe %w[general], source: :site, **Consent.question(:newsletter).to_consent
    mails = %w[merce@example.com ningu@example.com].map do |address|
      perform_enqueued_jobs { subscribe address }
      assert_redirected_to subscription_sent_path
      Fake::PostmarkGateway.sent.last[:mail].subject
    end

    assert_equal [2, 1], [Fake::PostmarkGateway.sent.size, mails.uniq.size]
  end

  test "twenty in a minute from one place are the most, whatever they say" do
    with_rate_limits do
      20.times { subscribe "persona#{it}@example.com", place: "192.0.2.1" }
      assert_equal 20, SubscriptionRequest.count
      assert_nothing_asked { subscribe "mes@example.com", place: "192.0.2.1" }
      assert_redirected_to new_subscription_path
      follow_redirect!
      assert_select "[role=alert]", /massa intents/

      subscribe "mes@example.com", place: "192.0.2.2"
      assert_equal 21, SubscriptionRequest.count
    end
  end

  test "nobody fills the mail of somebody else" do
    with_rate_limits do
      5.times { subscribe "merce@example.com", place: "192.0.2.#{it + 1}" }
      assert_nothing_asked { subscribe "MERCE@example.com", place: "192.0.2.9" }
      assert_equal 5, SubscriptionRequest.count
    end
  end

  test "programs do not use up the tries of an address" do
    with_rate_limits do
      6.times { subscribe "merce@example.com", place: "192.0.2.#{it + 1}", answer: "invented" }
      subscribe "merce@example.com", place: "192.0.2.9"
      assert_equal 1, SubscriptionRequest.count
    end
  end

  test "a program is refused, and so is a form in another site" do
    [{answer: nil}, {answer: "invented"}, {origin: nil}, {origin: "https://example.org"}, {origin: "null"}].each do |wrong|
      assert_nothing_asked { subscribe "nova@example.com", **wrong }
      assert_response :unprocessable_content, wrong.inspect
      assert_select "[role=alert]", /comprovar que ho enviï una persona/
      assert_select "input[name='subscription_request[email_address]'][value='nova@example.com']"
    end
  end

  test "while Cloudflare does not answer nothing is accepted, and a wrong key leaves an incident until it works" do
    Fake::TurnstileGateway.fail_with ApplicationGateway::Unavailable.new("503")
    assert_nothing_asked { subscribe "nova@example.com" }
    assert_response :unprocessable_content
    assert_empty Incident.all

    Fake::TurnstileGateway.fail_with ApplicationGateway::Refused.new("invalid-input-secret")
    2.times { assert_nothing_asked { subscribe "nova@example.com" } }
    assert_nothing_asked { subscribe "nova@example.com", answer: nil }
    assert_equal ["turnstile", 2], Incident.unsolved.sole.then { [it.kind, it.times] }
    assert_match(/formulari/, Incident.sole.label)

    Fake::TurnstileGateway.fail_with nil
    subscribe "nova@example.com"
    assert_empty Incident.unsolved
  end

  test "whoever confirms after the text has changed has to ask again" do
    [editions(:newsletter_ca), editions(:privacy_ca)].each do |edition|
      perform_enqueued_jobs { subscribe "nova@example.com" }
      get last_link
      edition.update_columns state: "archived"
      press_confirmation
      assert_select "h1", "Aquest enllaç ja no serveix"
      assert_nil Identity.find_by(email_address: "nova@example.com")

      edition.update_columns state: "live"
    end
    get last_link
    opened = SubscriptionRequest.order(:created_at).last.tap(&:usable?)
    editions(:newsletter_ca).update_columns state: "archived"
    assert_nil opened.confirm, "the text changed while the button was being pressed"

    editions(:newsletter_ca).update_columns state: "live"
    press_confirmation
    editions(:newsletter_ca).update_columns state: "archived"
    get last_link
    assert_select "h1", "Confirma la subscripció", "a link that was used still leads to the subjects"
  end

  test "whoever confirms a second address gets the newsletter there" do
    contacts(:merce).add_address "merce.nova@example.com"
    contacts(:merce).leave_newsletter because: :dead_address
    perform_enqueued_jobs { subscribe "merce.nova@example.com" }
    get last_link
    press_confirmation

    assert_equal ["merce.nova@example.com", %w[general]], contacts(:merce).reload.then { [it.email_address, it.subjects] }
    assert_equal contacts(:merce), identities(:merce).reload.contact
  end

  test "the link ends after a week" do
    perform_enqueued_jobs { subscribe "nova@example.com" }
    link = last_link

    travel 8.days
    get link
    assert_select "h1", "Aquest enllaç ja no serveix"
    post subscription_confirmation_path, params: {secret: SubscriptionRequest.sole.secret}
    assert_nil Identity.find_by(email_address: "nova@example.com")
  end

  test "an old link does not bring back somebody who has left" do
    perform_enqueued_jobs { subscribe "nova@example.com" }
    link = last_link
    2.times do
      get link
      press_confirmation
      contact = Identity.find_by!(email_address: "nova@example.com").contact
      contact.leave_newsletter because: :asked
    end

    assert_equal 1, Subscription.count
    assert_select "[role=status]", 0
  end

  test "a used link does not bring back a contact that the board deleted" do
    perform_enqueued_jobs { subscribe "nova@example.com" }
    get last_link
    press_confirmation
    Identity.find_by!(email_address: "nova@example.com").contact.destroy!

    get last_link
    assert_no_difference(-> { Contact.count }) { press_confirmation }
    assert_select "h1", "Aquest enllaç ja no serveix"
  end

  test "a contact without a language gets that of the page, and one with a language keeps it" do
    {contacts(:jordi) => "ja", contacts(:merce) => "ca"}.each do |contact, language|
      perform_enqueued_jobs { subscribe contact.email_address, path: "/ja/butlleti" }
      get last_link
      press_confirmation
      assert_equal [language, %w[general]], contact.reload.then { [it.language, it.subjects] }
    end
  end

  test "mail that would not arrive is not sent, and leaves no incident" do
    perform_enqueued_jobs { subscribe "nova@example.org" }

    assert_equal 1, SubscriptionRequest.count
    assert_empty Fake::PostmarkGateway.sent
    assert_empty Incident.all
  end

  test "an address that Postmark refuses leaves no incident, and another refusal does" do
    Fake::PostmarkGateway.fail_with PostmarkGateway::Undeliverable.new("406")
    perform_enqueued_jobs { subscribe "nova@example.com" }
    assert_redirected_to subscription_sent_path
    assert_empty Incident.all

    Fake::PostmarkGateway.fail_with ApplicationGateway::Refused.new("401")
    perform_enqueued_jobs { subscribe "nova@example.com" }
    assert_equal 1, Incident.unsolved.count
  end

  test "a person leaves one subject, adds another and leaves all, without signing in" do
    secret = reader %w[general activities]
    get preferences_path(secret:)
    assert_equal %w[general activities], css_select("input[type=checkbox][checked]").pluck("value")
    assert_select "form div", /accepteu la política de privacitat/

    choose secret, %w[general classes invented]
    assert_select "[role=status]", "Canvis desats."
    assert_equal %w[classes general], contacts(:merce).subjects.sort

    parts(:newsletter).switch_off
    leave_all
    assert_select "[role=status]", "Fet. No rebràs cap més butlletí del Casal."
    assert_empty contacts(:merce).subjects
    assert_equal %w[asked], contacts(:merce).subscriptions.distinct.pluck(:left_because)
  end

  test "an old page of the subjects does not bring back what the person has left since" do
    secret = reader %w[general activities]
    get preferences_path(secret:)
    contacts(:merce).leave_newsletter because: :complaint

    choose secret, %w[general]
    assert_empty contacts(:merce).subjects
    assert_select "[role=status]", "Fet. No rebràs cap més butlletí del Casal."
  end

  test "while the text is not published a person can still leave" do
    secret = reader %w[general]
    editions(:newsletter_ca, :newsletter_ja).each { it.update_columns state: "archived" }
    get preferences_path(secret:)
    assert_select "input[type=checkbox][checked]", 1

    choose secret, []
    assert_empty contacts(:merce).subjects
  end

  test "whoever adds a subject after the text has changed reads it first" do
    secret = reader %w[general]
    patch preferences_path, params: {secret:, subjects: %w[classes], shown: %w[general], read: "old"}
    follow_redirect!

    assert_select "[role=alert]", /torna a triar/
    assert_empty contacts(:merce).subjects
  end

  test "the link opens for years and after two contacts are joined, and an invented one does not" do
    secret = reader %w[general]
    travel 5.years
    Contact::Merge.new(contacts(:jordi), contacts(:merce)).call
    get preferences_path(secret:)
    assert_select "input[type=checkbox][checked]", 1

    ["invented", "", SubscriptionRequest.new(id: "x").secret].each do |wrong|
      get preferences_path(secret: wrong)
      assert_select "h1", "Aquest enllaç no serveix"
      patch preferences_path, params: {secret: wrong}
      assert_redirected_to preferences_path
    end
    assert_equal %w[general], contacts(:jordi).subjects
  end

  test "a spam complaint or an address that does not exist stops all the subjects" do
    {"SpamComplaint" => "complaint", "HardBounce" => "dead_address"}.each do |type, reason|
      secret = reader %w[general activities classes patufets]
      subscribe "merce@example.com"
      assert_equal 1, SubscriptionRequest.count
      postmark({Type: type, Email: "Merce@example.com", ID: type.hash})

      assert_empty contacts(:merce).subjects
      assert_equal 4, contacts(:merce).subscriptions.where(left_because: reason).count
      assert_empty SubscriptionRequest.all, "a link that was sent before does not count either"
      get preferences_path(secret:)
      assert_select "input[type=checkbox]", 4
    end
  end

  test "a second address stops the newsletter with a complaint, and not when it no longer exists" do
    reader %w[general]
    contacts(:merce).add_address "old@example.com"
    postmark({Type: "HardBounce", Email: "old@example.com", ID: 1})
    assert_equal %w[general], contacts(:merce).subjects

    postmark({Type: "SpamComplaint", Email: "old@example.com", ID: 2})
    assert_empty contacts(:merce).subjects
  end

  test "what is not a complaint, is about somebody unknown, or does not come from Postmark changes nothing" do
    reader %w[general]
    postmark({Type: "Transient", Email: "merce@example.com", ID: 1})
    postmark({RecordType: "Delivery", Recipient: "merce@example.com"})
    postmark({Type: "SpamComplaint", Email: "ningu@example.com", ID: 2})
    assert_equal 3, WebhookEvent.done.count

    assert_no_difference -> { WebhookEvent.count } do
      postmark({Type: "SpamComplaint", Email: "merce@example.com", ID: 3}, password: "wrong")
      assert_response :unauthorized
    end
    assert_equal %w[general], contacts(:merce).subjects
  end

  test "the same message twice is one, and two without a number are two" do
    2.times { postmark({RecordType: "Bounce", Type: "Transient", Email: "merce@example.com", ID: 7}) }
    assert_equal 1, WebhookEvent.count
    postmark({RecordType: "SpamComplaint", Type: "SpamComplaint", Email: "merce@example.com", ID: 7})
    %w[a b b].each { postmark({RecordType: "SubscriptionChange", Recipient: "#{it}@example.com"}) }
    assert_equal 4, WebhookEvent.count
    assert_no_match(/example/, WebhookEvent.pluck(:outside_id).join)
  end

  test "the board sees the subjects of a contact and stops them" do
    reader %w[general classes]
    sign_in members(:anna)
    get gestio_contact_path(contacts(:merce))
    assert_equal ["Butlletí general", "Classes de català"], css_select("#newsletter h3").map(&:text).sort

    delete gestio_contact_subscription_path(contacts(:merce))
    follow_redirect!
    assert_select "#newsletter li", text: /La junta l'en va donar de baixa/, count: 2
    assert_select "#newsletter form", 0
    assert_empty contacts(:merce).subjects
  end

  test "the log has no address of whoever subscribes" do
    output = StringIO.new
    logger = ActiveSupport::TaggedLogging.new(ActiveSupport::Logger.new(output, level: :info))
    Rails.logger.broadcast_to logger
    perform_enqueued_jobs { subscribe "nova@example.com" }
    postmark({Type: "SpamComplaint", Email: "nova@example.com", ID: 1})

    assert_includes output.string, "Open::SubscriptionsController#create"
    assert_includes output.string, "Hooks::PostmarkController#create"
    assert_no_match(/nova@/, output.string)
  ensure
    Rails.logger.stop_broadcasting_to logger
  end

  private

  # What the browser sends, field by field, so that a field that is missing in the page is noticed.
  def fill_in_box(page, address)
    get page
    form = css_select("form[action$='/butlleti']").sole
    fields = form.css("input[name]").to_h { [it["name"], it["value"]] }
    post form["action"], params: fields.merge("subscription_request[email_address]" => address), headers: {"Origin" => ORIGIN}
  end

  def press_confirmation
    form = css_select("main form").sole
    post form["action"], params: form.css("input[name]").to_h { [it["name"], it["value"]] }
    follow_redirect!
  end

  def reader(subjects)
    contacts(:merce).subscribe subjects, source: :site, **Consent.question(:newsletter).to_consent
    identities(:merce).newsletter_secret
  end

  def choose(secret, subjects)
    patch preferences_path, params: {secret:, subjects:, shown: css_select("main form").first.css("input[name='shown[]']").pluck("value"), read: css_select("input[name=read]").sole["value"]}
    follow_redirect!
  end

  def leave_all
    form = css_select("main form").last
    patch form["action"], params: URI.encode_www_form(form.css("input[name]").map { [it["name"], it["value"]] })
    follow_redirect!
  end

  def postmark(message, password: "right")
    with_keys postmark_webhook_password: "right" do
      perform_enqueued_jobs do
        post "/hooks/postmark", params: message.to_json, headers: {"Content-Type" => "application/json", "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("postmark", password)}
      end
    end
  end

  def assert_nothing_asked(&) = assert_no_difference(-> { SubscriptionRequest.count }, &)
end
