require "test_helper"
require "support/forgery_protection"

class NewsletterIssuesTest < ActionDispatch::IntegrationTest
  include ActionMailer::TestHelper
  include ForgeryProtection

  setup do
    @issue, @reader = newsletter_issues(:autumn), contacts(:merce)
    @secret = @reader.identity.newsletter_secret
    @reader.subscribe %w[general activities patufets], source: :site, **Consent.question(:newsletter).to_consent
    sign_in members(:anna)
  end

  test "a member makes an issue, which already has the activities, and sees how it will be" do
    get gestio_newsletter_issues_path
    assert_select "h2 a", "Butlletí de tardor"
    post gestio_newsletter_issues_path, params: {edition: {title: "Butlletí de Nadal", language: "ca"}, record: {subject: "general"}}
    issue = NewsletterIssue.newest_first.first
    assert_redirected_to gestio_newsletter_issue_text_path(issue, "ca")
    follow_redirect!

    assert_select "section[data-kind=activity_card] option[selected]", /Castanyada/
    assert_select "input[type=submit][value=Aprova]"
    assert_select "#status-ca", /Hi falta: «Escriu aquí les novetats, o esborra aquest bloc»/

    get gestio_newsletter_issue_preview_path(issue, text_language: "ca")
    assert_select "main p", /Assumpte:\s+Butlletí de Nadal/
    assert_match "Castanyada", css_select("iframe").sole["srcdoc"]
  end

  test "a title is needed, and what was chosen stays" do
    assert_no_difference(-> { NewsletterIssue.count }) do
      post gestio_newsletter_issues_path, params: {edition: {title: " ", language: "ja"}, record: {subject: "classes"}}
    end
    assert_response :unprocessable_content
    assert_select "option[selected][value=classes]"
    assert_select "option[selected][value=ja]"
  end

  test "the mail can be seen in each language and in both" do
    [[{text_language: "ca"}, "Català", ["Butlletí de tardor"]], [{text_language: "ja"}, "Japonès", ["秋のニュースレター"]], [{both: "1"}, /\ATots dos/, ["Butlletí de tardor", "秋のニュースレター"]]].each do |asked, current, titles|
      get gestio_newsletter_issue_preview_path(@issue, asked)
      assert_equal titles, Nokogiri::HTML5(css_select("iframe").sole["srcdoc"]).css("h1").map { it.text.strip }
      assert_select "nav[aria-label='Idioma del correu'] [aria-current=page]", {count: 1, text: current}
    end
  end

  test "while there is one text, it is what every version shows" do
    @issue.editions.where(language: "ja").destroy_all
    [{text_language: "ja"}, {both: "1"}].each do |asked|
      get gestio_newsletter_issue_preview_path(@issue, asked)
      assert_equal ["Butlletí de tardor"], Nokogiri::HTML5(css_select("iframe").sole["srcdoc"]).css("h1").map { it.text.strip }
      assert_select "nav[aria-label='Idioma del correu'] [aria-current=page]", {count: 1, text: "Català"}
    end
  end

  test "without a text there is nothing to see, and the editor has no link to it" do
    @issue.editions.destroy_all
    get gestio_newsletter_issue_text_path(@issue, "ca")
    assert_select "a[href*=mostra]", 0
    get gestio_newsletter_issue_preview_path(@issue, text_language: "ca")
    assert_response :not_found
  end

  test "a copy opens in the editor, for the same people" do
    post gestio_newsletter_issue_duplicate_path(@issue)
    copy = NewsletterIssue.newest_first.first

    assert_not_equal @issue, copy
    follow_redirect!
    assert_equal gestio_newsletter_issue_text_path(copy, "ca"), path
    assert_select "#settings select option[selected][value=activities]"
  end

  test "whom an issue is for can change" do
    get gestio_newsletter_issue_text_path(@issue, "ca")
    form = css_select("#settings form").find { it.at_css("select") }
    typed = form.css("input[name]").to_h { [it["name"], it["value"]] }
    post form["action"], params: typed.merge("record[subject]" => "classes")

    assert_redirected_to gestio_newsletter_issue_text_path(@issue, "ca")
    assert_equal "classes", @issue.reload.subject
  end

  test "an approval can be withdrawn, and an earlier version approved again" do
    approved = @issue.live_edition("ca")
    delete gestio_newsletter_issue_text_publication_path(@issue, text_language: "ca", live: approved.mark)
    follow_redirect!
    assert_select "[role=status]", "S'ha retirat l'aprovació."
    assert_nil @issue.reload.live_edition("ca")

    post gestio_newsletter_issue_text_edition_return_path(@issue, "ca", approved)
    follow_redirect!
    assert_select "[role=status]", /S'ha tornat a aprovar aquella versió/
    assert_equal "Butlletí de tardor", @issue.reload.live_edition("ca").title
  end

  test "an earlier version whose activity was cancelled meanwhile is not approved again, and the one that counts stays" do
    earlier = @issue.live_edition("ca")
    @issue.save_draft("ca", seen: earlier.mark, by: members(:anna), title: "Nou", blocks: []).publish(by: members(:anna))
    activities(:chestnuts).update_columns cancelled_at: 1.day.ago

    post gestio_newsletter_issue_text_edition_return_path(@issue, "ca", earlier)
    follow_redirect!
    assert_select "[role=alert]", "Aquella versió ja no es pot aprovar, i no ha canviat res. L'activitat s'ha anul·lat."
    assert_equal "Nou", @issue.reload.live_edition("ca").title
    assert_predicate earlier.reload, :archived?
  end

  test "an earlier version shows its activity in its own language" do
    days = %w[ca ja].to_h { [it, I18n.l(activities(:chestnuts).starts_at.to_date, format: :weekday, locale: it)] }
    assert_equal 2, days.values.uniq.size
    days.each do |language, day|
      get gestio_newsletter_issue_text_edition_path(@issue, language, @issue.live_edition(language))
      assert_select "article[lang=#{language}] p.text-sm", /\A#{Regexp.escape day}/
    end
  end

  test "a text with a link that a mail cannot follow says so under its block" do
    block = Block.new_id
    patch gestio_newsletter_issue_text_publication_path(@issue, text_language: "ca"),
      params: {title: "Nou", seen: @issue.newest_edition("ca").mark, block_order: block, blocks: {block => {kind: "text", body: "<p><a href='#inscripcio'>Vine</a></p>"}}}

    assert_response :unprocessable_content
    assert_select "turbo-stream[target=errors-#{block}] [role=alert]", /comença amb #/
  end

  test "to approve says that nothing was sent" do
    draft = @issue.save_draft("ca", seen: @issue.newest_edition("ca").mark, by: members(:anna), title: "Nou", blocks: [])
    assert_no_enqueued_emails do
      patch gestio_newsletter_issue_text_publication_path(@issue, text_language: "ca"), params: {title: "Nou", seen: draft.mark, block_order: ""}
    end

    assert_redirected_to gestio_newsletter_issue_text_path(@issue, "ca")
    follow_redirect!
    assert_select "[role=status]", "Aprovat. S'envia a part, des de dalt de la pàgina."
    assert_empty Fake::PostmarkGateway.sent
  end

  test "an activity that cannot be in the mail any more stays chosen, with the reason" do
    activities(:chestnuts).update_columns cancelled_at: 1.day.ago
    get gestio_newsletter_issue_text_path(@issue, "ca")

    assert_select "section[data-kind=activity_card] option[selected]", {count: 2, text: /Castanyada/}
    assert_select "section[data-kind=activity_card] p", {count: 2, text: "Al correu no hi surt. L'activitat s'ha anul·lat."}
  end

  test "the first one keeps its people and its place, and another can be deleted" do
    NewsletterIssue.write_welcome
    welcome = NewsletterIssue.welcome.sole
    get gestio_newsletter_issue_text_path(welcome, "ca")
    assert_select "#settings", /No es pot esborrar/
    assert_select "#settings select, #settings input[value=delete]", 0
    delete gestio_newsletter_issue_path(welcome)
    assert_match(/diu que la web és nova/, flash[:alert])
    assert NewsletterIssue.exists?(welcome.id)

    get gestio_newsletter_issue_text_path(@issue, "ca")
    assert_select "#settings select option[selected][value=activities]"
    delete gestio_newsletter_issue_path(@issue)
    assert_not NewsletterIssue.exists?(@issue.id)
  end

  test "opening the link of a mail changes nothing, and one press leaves that subject and keeps the others" do
    reset!
    get newsletter_departure_path(secret: @secret, subject: "patufets")
    assert_select "main p", /Casal Patufet/
    assert_equal %w[activities general patufets], @reader.subjects.sort

    protect_from_forgery { press }
    assert_select "[role=status]", "No rebràs més correus d'aquest tema: Casal Patufet."
    assert_equal ["Activitats", "Butlletí general"], css_select("main li").map { it.text.strip }.sort
    assert_equal %w[activities general], @reader.subjects.sort
    assert_select "a[hreflang=ja][href=?]", newsletter_departure_path(secret: @secret, subject: "patufets", locale: "ja")
    assert_equal ["asked"], @reader.subscriptions.where.not(left_at: nil).map(&:left_because)

    get newsletter_departure_path(secret: @secret, subject: "patufets")
    assert_select "main p", /Ja no reps correus/
    assert_select "main form", 0
  end

  test "one press in the first issue ends all of it, also while the part is off" do
    reset!
    parts(:newsletter).switch_off
    get newsletter_departure_path(secret: @secret, locale: "ja")
    press

    assert_select "[role=status]", "今後、カザルのニュースレターは届きません。"
    assert_empty @reader.subjects

    get newsletter_departure_path(secret: @secret, locale: nil)
    assert_select "main p", "Ja no reps cap butlletí del Casal."
    assert_select "main form", 0
  end

  test "the button of a mail program leaves too, with no form of ours and no redirect" do
    reset!
    protect_from_forgery { post newsletter_departure_path(secret: @secret, subject: "activities"), params: {"List-Unsubscribe" => "One-Click"} }

    assert_response :success
    assert_equal %w[general patufets], @reader.subjects.sort
  end

  test "a link with half a subject leaves nothing, where one without would leave all" do
    reset!
    ["activit", ""].each do |subject|
      get newsletter_departure_path(secret: @secret, subject:)
      assert_select "h1", "Aquest enllaç no serveix"
      post newsletter_departure_path(secret: @secret, subject:)

      assert_response :not_found
      assert_equal 3, @reader.subjects.size
    end
  end

  test "an invented link changes nothing" do
    reset!
    get newsletter_departure_path(secret: "invented", subject: "general")
    assert_select "h1", "Aquest enllaç no serveix"
    post newsletter_departure_path(secret: "invented", subject: "general")

    assert_response :not_found
    assert_equal 3, @reader.subjects.size
  end

  private

  def press
    form = css_select("main form").sole
    post form["action"], params: form.css("input[name]").to_h { [it["name"], it["value"]] }
  end
end
