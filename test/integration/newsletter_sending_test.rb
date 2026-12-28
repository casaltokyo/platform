require "test_helper"
require "support/newsletter_readers"

class NewsletterSendingTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper
  include NewsletterReaders

  setup do
    @issue, @merce = newsletter_issues(:autumn), contacts(:merce)
    read @merce, "activities"
    sign_in members(:anna)
  end

  test "the page says how many would get it and how many get it now, and the button sends it" do
    reader "pere", "activities", at: "example.org"
    open_issue
    assert_select "#sending strong", "2 persones"
    assert_select "#sending strong", "1 persona"
    assert_select "#sending p", /encara no surten per a tothom.*«Correu/m
    assert_select "#sending button", "Envia'l a 1 persona"

    press_send
    assert_select "[role=status]", "S'està enviant a 1 persona."
    assert_select "#sending p", /Falta 1 persona/
    carry_out
    open_issue
    assert_select "#sending p", "Ha sortit per a 1 persona."
    assert_equal %w[merce@example.com], written_to
  end

  test "with mail for everybody the page names one number" do
    NewsletterIssue.create! purpose: "welcome", sent_at: 1.day.ago
    reader "pere", "activities", at: "example.org"
    for_everybody do
      open_issue
      assert_select "#sending strong", 1
      assert_select "#sending button", "Envia'l a 2 persones"
      press_send
      assert_select "#sending p", /Enviat per a tothom .* per Anna Prova/
    end
    assert_select "#sending form", 0
    assert_select "input[type=submit][value=Aprova]", 0
  end

  test "what is missing is said, with where to write the address, and there is no button" do
    registered_addresses(:association).destroy!
    open_issue
    assert_select "#sending li", /Falta l'adreça registrada/ do
      assert_select "a[href=?]", gestio_registered_address_path
    end
    assert_select "#sending button", "Envia-me'n una prova"
    assert_select "#sending button", {text: /Envia'l/, count: 0}

    post gestio_newsletter_issue_sending_path(@issue), params: {seen: @issue.sending_mark}
    follow_redirect!
    assert_select "[role=alert]", /No s'ha enviat/
    assert_empty @issue.deliveries
  end

  test "a page that is older than the list sends nothing" do
    open_issue
    read contacts(:jordi), "activities"
    press_send
    assert_select "[role=alert]", /ha canviat el text o el nombre/
    assert_empty @issue.deliveries
  end

  test "a trial goes to the member alone, also while the text is not approved" do
    editions(:autumn_ja).update_columns state: "draft"
    perform_enqueued_jobs { post gestio_newsletter_issue_trial_path(@issue) }

    mail = mails.sole
    assert_equal [["anna@example.com"], "[Prova] Butlletí de tardor / 秋のニュースレター"], [mail.destinations, mail.subject]
    assert_empty @issue.deliveries
    assert_empty mail.message_stream.to_s
    assert_equal members(:anna).identity, reader_of(mail)

    parts(:newsletter).switch_off
    assert_no_enqueued_emails { post gestio_newsletter_issue_trial_path(@issue) }
    assert_match "apagada", flash[:alert]
  end

  test "the board sees whom Postmark refused, and who is unclear" do
    read contacts(:jordi), "activities"
    Fake::PostmarkGateway.refusals["jordi@example.com"] = 406
    send_out
    carry_out
    @issue.deliveries.find_by!(contact: @merce).update! state: "waiting"
    @issue.batches.sole.update_columns state: "failed"
    open_issue

    assert_select "#refused a[href=?]", gestio_contact_path(contacts(:jordi))
    assert_select "#unclear a", "Mercè Prova"
    assert_select "#sending p", {text: /Falta/, count: 0}
  end

  test "a sending that stopped leads to the incident, and not to wait" do
    send_out
    parts(:newsletter).switch_off
    carry_out
    open_issue

    assert_select "#sending p", /no ha sortit per a 1 persona/ do
      assert_select "a[href=?]", gestio_incidents_path
    end
    assert_select "#sending p", {text: /Falta 1 persona/, count: 0}
  end

  test "without a text there is no trial" do
    empty = NewsletterIssue.create!
    get gestio_newsletter_issue_text_path(empty, "ca")
    assert_select "#sending"
    assert_select "#sending button", 0
    assert_no_enqueued_emails { post gestio_newsletter_issue_trial_path(empty) }
    assert_response :not_found
  end

  test "an editor that was open when the issue was sent is told so" do
    @issue.update! sent_at: Time.current, sent_by: members(:anna)
    patch gestio_newsletter_issue_text_publication_path(@issue, "ca"), as: :turbo_stream
    assert_response :unprocessable_content
    assert_match "ja s'ha enviat", CGI.unescapeHTML(response.body)
  end

  test "an issue that was sent keeps its text, also from the page of its versions" do
    old = editions(:autumn_ca)
    @issue.save_draft("ca", seen: old.mark, by: members(:anna), title: "Nou", blocks: [{kind: "text", body: "<p>Hola</p>"}]).publish(by: members(:anna))
    @issue.update! sent_at: Time.current, sent_by: members(:anna)
    post gestio_newsletter_issue_text_edition_return_path(@issue, "ca", old)

    assert_match "ja s'ha enviat", flash[:alert]
    assert_equal "archived", old.reload.state
    open_issue
    assert_select "#settings", /no es pot canviar ni esborrar/i
  end

  test "somebody leaves with the button of Postmark, or its page, and only that subject ends" do
    read @merce, "patufets"
    change_at_postmark "Origin" => "Recipient"
    assert_equal %w[activities], @merce.subjects
  end

  test "what we told Postmark ourselves, another stream, or a forged message changes nothing" do
    read @merce, "patufets"
    change_at_postmark "Origin" => "Customer"
    change_at_postmark "Origin" => "Recipient", "MessageStream" => "outbound"
    change_at_postmark "Origin" => "Recipient", "SuppressSending" => false
    change_at_postmark "Origin" => "Recipient", "SuppressionReason" => "HardBounce"
    change_at_postmark "Origin" => "Admin", "SuppressSending" => false, "SuppressionReason" => nil
    change_at_postmark "Origin" => "Recipient", :password => "wrong"
    assert_response :unauthorized

    assert_equal %w[activities patufets], @merce.subjects.sort
  end

  test "the address is written once, and a second member sees what the first one wrote" do
    registered_addresses(:association).destroy!
    get gestio_registered_address_path
    save_address "", "", method: :post
    assert_response :unprocessable_content
    assert_select "[role=alert]", 2

    save_address "東京都見本区例町4", "4 Reimachi", method: :post
    assert_redirected_to gestio_registered_address_path
    save_address "東京都見本区例町5", "5 Reimachi", method: :post
    assert_response :unprocessable_content
    assert_select "form [role=alert] dd", "東京都見本区例町4"
    save_address "東京都見本区例町5", "5 Reimachi", method: :patch
    assert_equal ["5 Reimachi"], RegisteredAddress.pluck(:in_latin_letters)
  end

  test "the streams of Postmark are made with one command" do
    require "rake"
    Rails.application.load_tasks unless Rake::Task.task_defined?("newsletter:prepare_postmark")
    assert_output(/newsletter-general: webhook updated/) { Rake::Task["newsletter:prepare_postmark"].execute }

    asked = Fake::PostmarkGateway.sent
    assert_equal Subscription::SUBJECTS.map { "newsletter-#{it}" }, asked.pluck(:id)
    assert_equal ["http://example.com/hooks/postmark"], asked.pluck(:hook).uniq
  end

  private

  def open_issue = get(gestio_newsletter_issue_text_path(@issue, "ca"))

  def press_send
    form = css_select("#sending form[action*=enviament]").sole
    post form["action"], params: form.css("input[name]").to_h { [it["name"], it["value"]] }
    follow_redirect!
  end

  def save_address(in_japanese, in_latin_letters, method:)
    read = css_select("input[name=settings_read]").first&.[]("value")
    public_send method, gestio_registered_address_path, params: {settings_read: read, registered_address: {in_japanese:, in_latin_letters:}}
  end

  def change_at_postmark(changes)
    password = changes.delete(:password) || "secret"
    message = {RecordType: "SubscriptionChange", Recipient: "merce@example.com", MessageStream: "newsletter-patufets", SuppressSending: true, SuppressionReason: "ManualSuppression"}.stringify_keys.merge(changes)
    with_keys(postmark_webhook_password: "secret") do
      perform_enqueued_jobs(only: CarryOutJob) do
        post hooks_postmark_path, params: message.to_json, headers: {"Content-Type" => "application/json", "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("postmark", password)}
      end
    end
  end
end
