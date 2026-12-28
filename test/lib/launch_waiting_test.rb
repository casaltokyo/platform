require "test_helper"
require "support/live_site"
require "support/sample_corrections"

class LaunchWaitingTest < ActiveSupport::TestCase
  include LiveSite
  include SampleCorrections

  KEYS = {openrouter_api_key: "x", postmark_api_token: "real", stripe_publishable_key: "pk_live_x", stripe_secret_key: "sk_live_x", stripe_webhook_secret: "whsec_x"}
  POSTMARK = "https://api.postmarkapp.com/messages/outbound"

  setup do
    LegalText.write_missing
    LegalText.find_each { |text| %w[ja ca].each { publish text, it } }
    [Correction, ImportedRecord, CalendarRow, ActivityPair, Incident].each(&:delete_all)
    Photo.where.not(held_at: nil).delete_all
    DutyTurn.create_with(member: members(:anna)).find_or_create_by!(starts_on: DutyTurn.beginning_on(Date.current))
    Launch::Confirmations::ALL.each { LaunchStep.finish it.name }
    @sentences = []
    @recipient = "somebody@example.com"
    @offers = [{model_id: "anthropic/claude-sonnet-5.6", tag: "google-vertex/global", safety_retention: false}]
    answer_for_services
  end

  test "when everybody has done their part nothing waits" do
    assert_empty waiting
  end

  test "a sentence of the platform that nobody has approved waits" do
    @sentences = Wording.new.sentences.first(1)
    assert_equal ["1 sentence of the platform is not approved. docs/runbook.md says how, under \"Approve the wording\"."], waiting
    stub_const(Wording, :FOLDER, Pathname(Dir.mktmpdir)) do
      Wording::FOLDER.join("english.yml").write "{}"
      Wording::FOLDER.join("approved.yml").write "{}"
      assert on_the_server(**KEYS) { Launch::Waiting.new(mail_records:).list.grep(/sentences of the platform are not approved/) }.one?
    end
    assert_includes Rails.root.join("docs/runbook.md").read, "## Approve the wording"
  end

  test "each part that the opening needs is named while it is off" do
    %i[activities sign_ups mail_to_everybody].each do |name|
      Part[name].switch_off
      assert_includes waiting, "The part \"#{Part[name].label}\" is off. Switch it on under \"Parts\" in the workspace."
      Part[name].switch_on
    end
    Part[:newsletter].switch_off
    assert_empty waiting
  end

  test "the trial key of Postmark, and none at all, are refused" do
    assert_match "still has the trial key of Postmark", waiting(postmark_api_token: "POSTMARK_API_TEST").sole
    assert_match "The mail has no key", waiting(postmark_api_token: nil).sole
    assert_not_requested :get, /postmarkapp/
  end

  test "a mail has to have arrived outside the domain, and the domain has to name Postmark" do
    @recipient = "anna@#{mail_records.domain}"
    assert_match "No mail has reached an address outside casal.example yet", waiting.sole

    @recipient = "somebody@example.com"
    @event = "Bounced"
    assert_match "No mail has reached", waiting.sole

    @event = nil
    domain.records.delete ["pm-bounces.casal.example", Domain::Records::CNAME]
    assert_match "does not say yet that Postmark sends its mail", waiting.sole
  end

  test "a service that does not answer is not taken for a yes" do
    stub_request(:get, /postmarkapp/).to_return status: 500, body: "{}"
    stub_request(:get, OpenRouterGateway::KEEP_NOTHING).to_timeout

    assert_equal [/Postmark did not say/, /OpenRouter did not say/], waiting.zip([/Postmark did not say/, /OpenRouter did not say/]).map { |line, words| words if line.match? words }
  end

  test "test keys of Stripe are refused" do
    assert_match "keys of Stripe are those for trying", waiting(stripe_publishable_key: "pk_test_x", stripe_secret_key: "sk_test_x").sole
  end

  test "one real key of Stripe beside one for trying is refused, and so are real ones without the address of visitors" do
    assert_match "One key of Stripe is real and another is for trying", waiting(stripe_publishable_key: "pk_test_x").sole

    before, Rails.configuration.x.site_hosts = Rails.configuration.x.site_hosts, %w[new.example.com]
    assert_match "the site has only the address for trying", waiting.sole
  ensure
    Rails.configuration.x.site_hosts = before
  end

  test "a legal text that is not published in one of the languages is named with it" do
    LegalText.of("refunds").editions.where(language: "ja").live.update_all state: "archived"

    assert_equal "The legal text \"#{LegalText.of("refunds").label}\" is not published in Japanese. Fill in what is in square brackets and publish it, under \"Textos legals\".", waiting.sole
  end

  test "without the address of the association it does not open" do
    RegisteredAddress.delete_all

    assert_match "The address of the association is missing", waiting.sole
  end

  test "old texts wait until somebody reads them, then their corrections, and then what a later import brings" do
    bring posts: %w[a b].map { old_post(it, it.upcase, paragraph("Un dinà")) }
    assert_equal ["2 old texts have not been read for mistakes as they are now. docs/reading_the_old_texts.md says how."], waiting

    load_file findings_for(of("a"), finding("dinà", "dinar")), findings_for(of("b"))
    assert_equal ["1 correction of the old texts waits. Approve or refuse them under \"Correccions\"."], waiting

    approve_all
    assert_empty waiting

    import posts: [old_post("a", "A", paragraph("Un dinà")), old_post("b", "B", paragraph("Un sopar"))]
    load_file findings_for(of("b"))
    assert_equal ["1 text that the last import brought waits. Approve them under \"Correccions\"."], waiting
  end

  test "a choice between two texts, and what an import could not take, wait" do
    ImportedRecord.create! source: "wix", outside_id: "a", record: posts(:calcotada), language: "ca", theirs: {title: "Una altra"}, settings_digest: "x", text_digest: "x", reading: "x"
    ImportedRecord.create! source: "calendar", outside_id: "b", record: activities(:walk), notes: [{reason: "anchor"}]
    lines = waiting

    assert_includes lines, "1 text changed both here and in the old site. Choose which stays, under \"La web antiga\"."
    assert_includes lines, "1 old text has something that a person must look at. They are under \"La web antiga\"."
  end

  test "an activity of the board's sheet that can be here already waits" do
    CalendarRow.create! outside_id: "a", name: "Castanyada", kind_name: "free", starts_at: activities(:chestnuts).starts_at, ends_at: activities(:chestnuts).ends_at, settings_digest: "x"

    assert_equal ["1 activity can be there twice. Decide under \"Activitats repetides\"."], waiting
  end

  test "photos that nobody has looked at, and open incidents, wait" do
    photos(:path).update_columns held_at: Time.current
    Incident.create! key: "a", kind: "job", reason: "x"

    assert_equal ["1 photo waits. Somebody who knows who does not want to appear looks through them under \"Fotos per mirar\".",
      "1 thing failed and is still open. Try them again or close them under \"Incidències\"."], waiting
  end

  test "the inbox needs somebody on duty, and the classes a price" do
    DutyTurn.delete_all
    PackOffer.update_all on_sale: false
    LessonPack.delete_all

    assert_equal ["Nobody is on duty for the new messages. Choose the first turns under \"Torns de guàrdia\".", "There is no pack of classes on sale. Write the prices under \"Preus de les classes\"."], waiting
  end

  test "the service that reads the messages must keep nothing" do
    [[], [{model_id: "anthropic/claude-sonnet-5.6", tag: "google-vertex/global", safety_retention: true}], [{model_id: "anthropic/claude-sonnet-5.6", tag: "amazon-bedrock", safety_retention: false}]].each do |offers|
      @offers = offers
      assert_match "not among those that keep nothing", waiting.sole
    end
  end

  test "what only a person can see is asked until somebody confirms it, and of a part only while it is on" do
    LaunchStep.undo "phones"
    LaunchStep.undo "newsletter_mail"
    assert_equal %w[phones newsletter_mail], waiting.map { it[/launch:confirm\[(\w+)\]/, 1] }

    Part[:newsletter].switch_off
    assert_equal %w[phones], waiting.map { it[/launch:confirm\[(\w+)\]/, 1] }
  end

  private

  def waiting(**keys)
    on_the_server(**KEYS, **keys) { Launch::Waiting.new(mail_records:, sentences: @sentences).list }
  end

  def publish(text, language)
    text.save_draft(language, seen: text.newest_edition(language)&.mark, by: nil, title: "Prova", blocks: [{kind: "text", body: "<p>Hola</p>"}]).publish(by: nil) || raise("#{text.purpose} is not published")
    text.reload
  end

  def answer_for_services
    stub_request(:get, /#{Regexp.escape POSTMARK}\?/o).to_return { {body: {TotalCount: 1, Messages: [{MessageID: "m-1", Recipients: [@recipient]}]}.to_json, headers: {"Content-Type" => "application/json"}} }
    stub_request(:get, "#{POSTMARK}/m-1/details").to_return { {body: {MessageID: "m-1", MessageEvents: [{Type: @event || "Delivered", Recipient: @recipient}]}.to_json, headers: {"Content-Type" => "application/json"}} }
    stub_request(:get, OpenRouterGateway::KEEP_NOTHING).to_return { {body: {data: @offers}.to_json} }
  end
end
