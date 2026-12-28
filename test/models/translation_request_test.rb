require "test_helper"
require "support/sample_announcements"

class TranslationRequestTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleAnnouncements

  setup { @post, @anna = posts(:calcotada), members(:anna) }

  test "a translation arrives as a draft on behalf of whoever asked, and the text on the site stays until somebody publishes it" do
    write_catalan "Calçotada nova"
    proposal = answered(ask)

    draft = fresh.draft_edition("ja")
    assert_equal ["[Japanese] Calçotada nova", @anna], [draft.title, draft.saved_by]
    assert_not_predicate draft, :outdated?
    assert_equal ["accepted", @anna], [proposal.decision, proposal.decided_by]
    assert_equal "カルソッツパーティー", fresh.live_edition("ja").title
    assert_equal "in_draft", request.stage

    draft.publish by: members(:bernat)
    assert_equal "[Japanese] Calçotada nova", fresh.live_edition("ja").title
    assert_nil request.stage
  end

  test "every kind of block keeps its place, its photos, its links and its settings, and only words change" do
    @post = pages(:about)
    answered ask
    source, draft = fresh.newest_edition("ca"), fresh.draft_edition("ja")

    assert_equal Block::OF_PAGES.sort, source.blocks.map(&:kind).uniq.sort
    assert_equal source.texts.transform_values { it.sub(/\A(<p>)?/, "\\1[Japanese] ") }, draft.texts
    words = source.texts.transform_values { "x" }
    assert_equal source.contents_with(words), draft.contents_with(words)
    settings = ->(edition) { edition.blocks.map { |block| [block.kind, block.hidden, block.column, block.class.field_names.excluding(block.worded).index_with { block.public_send it }] } }
    assert_equal settings[source], settings[draft]
    assert_empty source.blocks.map(&:id) & draft.blocks.map(&:id)
  end

  test "what the record says about its texts decides which companies may get them" do
    keeps_nothing = [@post, requested, approved].map do |record|
      @post = record
      answered ask
      assert_predicate request.latest, :done?
      Fake::OpenRouterGateway.sent.last.dig(:question, :provider, :zdr)
    end
    assert_equal [nil, true, nil], keeps_nothing
  end

  test "an issue of the newsletter keeps its activities, and the sentences that somebody wrote are translated" do
    @post, card = newsletter_issues(:autumn), {kind: "activity_card", activity_id: activities(:chestnuts).id}
    write_catalan "Butlletí", [card.merge(sentences: "Vine!"), card]
    answered ask

    assert_equal [[card[:activity_id], "[Japanese] Vine!"], [card[:activity_id], nil]], fresh.draft_edition("ja").blocks.map { [it.activity_id, it.sentences] }
  end

  test "it works for every record with texts, from any of the two languages" do
    @post = posts(:only_japanese)
    answered ask("ca")
    assert_equal "[Catalan] 映画の夕べ", fresh.draft_edition("ca").title

    @post = pages(:home)
    answers { |text| text["text"].lines.map { "訳 #{it.strip}" }.join("\n") }
    answered ask
    assert_equal "訳 La comunitat catalana\n訳 a Tòquio", fresh.draft_edition("ja").title
  end

  test "each kind of block says which of its fields hold words" do
    worded = {"text" => %i[body], "picture" => %i[caption], "gallery" => [], "video" => %i[caption], "file" => %i[label], "button" => %i[label], "list" => [], "classes" => [], "columns" => [], "band" => %i[title], "activity_card" => %i[sentences], "announcement_card" => %i[sentences]}
    assert_equal worded, Block::KINDS.index_with { Block.of_kind(it).worded }
  end

  test "what has no words is not sent, and is in the translation as it was" do
    write_catalan "Títol", [{kind: "text", body: "<hr>"}, {kind: "text", body: "<p>Amagat</p>", hidden: true}, {kind: "picture", photo_id: photos(:hill).id, caption: ""}]
    proposal = answered(ask)

    assert_equal %w[title text_1_body], proposal.sent.dig("fields", "texts").pluck("name")
    blocks = fresh.draft_edition("ja").blocks
    assert_equal [["text", false], ["text", true], ["picture", false]], blocks.map { [it.kind, it.hidden] }
    assert_match "<hr>", blocks.first.body.body.to_html
    assert_equal [photos(:hill)], blocks.last.photos
  end

  test "a draft that somebody writes meanwhile stays, and the answer waits for a member" do
    answers { |text| save("ja", "人が書いた") && "訳" }
    proposal = answered(ask)

    assert_equal "人が書いた", fresh.draft_edition("ja").title
    assert_equal ["done", nil, "waiting"], [proposal.state, proposal.decision, request.stage]

    assert_raises(Edition::Conflict) { request.put_in_draft(proposal, seen: "another", by: @anna) }
    assert_nil proposal.reload.decision
    assert request.put_in_draft(proposal, seen: fresh.newest_edition("ja").mark, by: members(:bernat))
    assert_equal ["訳", members(:bernat)], fresh.draft_edition("ja").then { [it.title, it.saved_by] }
    assert_not request.put_in_draft(proposal, seen: fresh.newest_edition("ja").mark, by: @anna)
  end

  test "whoever has not seen the newest text does not ask for another in its place" do
    seen = fresh.newest_edition("ja").mark
    save "ja", "人が書いた"

    assert_raises(Edition::Conflict) { fresh.ask_for_translation("ja", seen:, by: @anna) }
    assert_empty Proposal.all
    answered ask
    assert_equal "[Japanese] Calçotada", fresh.draft_edition("ja").title
  end

  test "a source that changes while the assistant works leaves the translation outdated and writes nothing" do
    answers { |text| save("ca", "Un altre títol") && "訳" }
    proposal = answered(ask)

    assert_predicate proposal, :outdated?
    assert_equal ["outdated", nil], [request.stage, fresh.draft_edition("ja")]
    assert_not request.put_in_draft(proposal, seen: fresh.newest_edition("ja").mark, by: @anna)

    answers { "訳" }
    answered ask
    assert_equal "discarded", proposal.reload.decision
    assert_equal ["in_draft", "訳"], [request.stage, fresh.draft_edition("ja").title]
  end

  test "a source that is published while the assistant works is the same text" do
    write_catalan "Calçotada nova"
    answers do |_|
      fresh.draft_edition("ca")&.publish by: @anna
      "訳"
    end
    answered ask

    assert_equal "in_draft", request.stage
    assert_not_predicate fresh.draft_edition("ja"), :outdated?
  end

  test "a photo that is changed meanwhile is the new one in the translation" do
    picture = {id: Block.new_id, kind: "picture", photo_id: photos(:hill).id, caption: "Peu"}
    write_catalan "Títol", [picture]
    answers { |_| write_catalan("Títol", [picture.merge(photo_id: photos(:sun).id)]) && "訳" }
    answered ask

    assert_equal [photos(:sun)], fresh.draft_edition("ja").blocks.sole.photos
    assert_not_predicate fresh.draft_edition("ja"), :outdated?
  end

  test "a refusal, an answer cut short and one with missing texts each leave an incident and no draft" do
    asked = 0
    {"content_filter" => /no ha volgut/, "length" => /tallada/, "stop" => /incompleta/}.each do |finish_reason, sentence|
      stub_request(:post, OpenRouterGateway::ADDRESS).to_return(body: {choices: [{finish_reason:, message: {content: {texts: [{name: "title", text: "訳"}]}.to_json}}]}.to_json)
      proposal = on_the_server(openrouter_api_key: "key") { answered ask }

      assert_equal "failed", proposal.state
      assert_match sentence, request.incident.reason
      assert_equal ["failed", nil], [request.stage, fresh.draft_edition("ja")]
      assert_equal 1, Incident.unsolved.count
      assert_equal asked += 1, Proposal.count
    end

    answered ask
    assert_empty Incident.unsolved
    assert_equal "in_draft", request.stage
  end

  test "a new try from the incident writes the draft" do
    Fake::OpenRouterGateway.fail_with ApplicationGateway::Refused.new("no")
    proposal = answered(ask)
    Fake::OpenRouterGateway.fail_with nil
    perform_enqueued_jobs { Incident.sole.try_again }

    assert_predicate proposal.reload, :accepted?
    assert_not_nil fresh.draft_edition("ja")
  end

  test "a title that does not fit is not an answer" do
    answers { |text| "訳" * 201 }
    assert_equal "failed", answered(ask).state
    assert_nil fresh.draft_edition("ja")
  end

  test "links and addresses are those of the source, in any order" do
    html = %(<p>Mira <a href="/qui-som">qui som</a>, <a href="https://example.com/a">això</a> o https://example.com/b. Escriu a hola@example.com.</p>)
    write_catalan "Títol", [{kind: "text", body: html}]
    good = %(<p><a href="https://example.com/a">これ</a>か<a href="/qui-som">団体</a>、https://example.com/bをご覧ください。hola@example.comまで。</p>)
    [good.sub("/qui-som", "/altra"), good.sub("com/a", "org/a"), good.sub(%(<a href="/qui-som">団体</a>), "団体"), good.sub("hola@", "adeu@"), good.sub("com/b", "com/c"), good.sub("</p>", %( <a href="https://example.org">x</a></p>)),
      good.sub(%(<a href="/qui-som">団体</a>), %(団体<noscript><a href="/qui-som">団体</a></noscript>)),
      good.sub(%(<a href="/qui-som">団体</a>), %(<strong href="/qui-som">団体</strong>)), good.sub(%(<a href="/qui-som">団体</a>), %(団体<a href="/qui-som"></a>)),
      good.sub("</p>", %(<a href="https://example.org"> </a></p>))].each do |bad|
      answers { |text| (text["name"] == "title") ? "訳" : bad }
      assert_equal "failed", answered(ask).state, bad
      assert_match(/algun enllaç/, request.incident.reason)
      assert_nil fresh.draft_edition("ja")
    end

    answers { |text| (text["name"] == "title") ? "訳" : good }
    answered ask
    assert_equal good, fresh.draft_edition("ja").blocks.sole.body.body.to_html
  end

  test "what the cleaning would take away does not count as an answer" do
    answers { |text| (text["name"] == "title") ? "訳" : "<script>訳</script>" }
    assert_equal "failed", answered(ask).state
    assert_nil fresh.draft_edition("ja")
  end

  test "a title is plain text, and an address that it shows inside a tag is seen" do
    ["<script>https://example.org</script>訳", "訳 <https://example.org>"].each do |title|
      answers { |text| (text["name"] == "title") ? title : "<p>訳</p>" }
      assert_equal "failed", answered(ask).state, title
      assert_match(/algun enllaç/, request.incident.reason)
    end
  end

  test "an address in capitals is seen too" do
    answers { |text| (text["name"] == "title") ? "訳 HTTPS://EXAMPLE.ORG" : "<p>訳</p>" }
    assert_equal "failed", answered(ask).state
  end

  test "an address whose name begins with other letters is seen too" do
    answers { |text| (text["name"] == "title") ? "訳" : "<p>訳 https://日本.example/x</p>" }
    assert_equal "failed", answered(ask).state
  end

  test "an address with letters of any language is compared to its end, from both languages" do
    write_catalan "Títol", [{kind: "text", body: "<p>Mira https://example.com/東京 i https://example.com/Calçotada.</p>"}]
    good = "<p>https://example.com/東京をご覧ください。https://example.com/Calçotadaも。</p>"
    joined = "<p>https://example.com/東京とhttps://example.com/Calçotadaをご覧ください。</p>"
    {good.sub("東京", "大阪") => "failed", good.sub("tadaも", "tsも") => "failed", good.sub("東京", "東京/altra") => "failed",
     good.sub("</p>", "https://example.com/大阪</p>") => "failed", good.sub("東京", "東京とhttps://example.com/大阪") => "failed",
     good => "done", joined => "done"}.each do |body, state|
      answers { |text| (text["name"] == "title") ? "訳" : body }
      assert_equal state, answered(ask).state, body
    end

    task = Assistant::Translation.new(into: "ca", texts: {"block_body" => "<p>https://example.com/東京をご覧ください。</p>"})
    {"大阪" => :ai_other_links, "東京" => nil}.each do |place, wrong|
      given = {texts: [{name: "block_body", text: "<p>Mira https://example.com/#{place}.</p>"}]}
      assert_equal [wrong], [task.send(:wrong_with, given)]
    end
  end

  test "an address of Catalan words does not go on to another place, nor end in another word" do
    write_catalan "Títol", [{kind: "text", body: "<p>Mira https://calçotada.example. I https://example.com/col·lectiu també.</p>"}]
    good = "<p>https://calçotada.exampleをご覧ください。（https://example.com/col·lectiu）も。</p>"
    {good.sub("da.example", "da.example.org") => "failed", good.sub("da.example", "da.example:8080") => "failed", good.sub("da.example", "da.example@example.org") => "failed",
     good.sub("lectiu", "lecció") => "failed", good => "done"}.each do |body, state|
      answers { |text| (text["name"] == "title") ? "訳" : body }
      assert_equal state, answered(ask).state, body
    end
  end

  test "a text that only says how addresses begin can be translated, and hides no address" do
    write_catalan "Títol", [{kind: "text", body: "<p>Una adreça que comença per https:// és segura. Mira https://example.com/東京 avui.</p>"}]
    good = "<p>https://で始まるアドレスは安全です。https://example.com/東京をご覧ください。</p>"
    {good.sub("</p>", "https://example.com/大阪</p>") => "failed", good => "done"}.each do |body, state|
      answers { |text| (text["name"] == "title") ? "訳" : body }
      assert_equal state, answered(ask).state, body
    end
  end

  test "an address beside another paragraph, a bracket or a second mention is still the same one" do
    write_catalan "Títol", [{kind: "text", body: "<p>Mira 'https://example.com' (Tòquio) i www.example.com</p><p>Escriu a hola@example.com</p><p>Vine. O escriu a hola@example.com</p>"}]
    good = "<p>「https://example.com」(東京)とwww.example.com</p><p>hola@example.com</p><p>Kite</p>"
    answers { |text| (text["name"] == "title") ? "訳" : good.sub("www.example.com", "www.example.org") }
    assert_equal "failed", answered(ask).state

    answers { |text| (text["name"] == "title") ? "訳" : good }
    answered ask
    assert_equal "in_draft", request.stage
  end

  test "what comes back is cleaned like what a member writes" do
    answers { |text| (text["name"] == "title") ? "<b>訳</b>" : %(<p onclick="alert(1)">訳<script>alert(1)</script><img src="https://example.org/x.png"></p>) }
    answered ask

    draft = fresh.draft_edition("ja")
    assert_equal ["<p>訳</p>", "<b>訳</b>"], [draft.blocks.sole.body.body.to_html, draft.title]
  end

  test "a word of the glossary goes with the request and arrives in the draft" do
    GlossaryEntry.delete_all
    GlossaryEntry.create! catalan: "davantal", japanese: "前掛け", note: "No és un uniforme"
    GlossaryEntry.create! catalan: "gralla", japanese: "グラリャ"
    Fake::OpenRouterGateway.answers["translation"] = ->(fields) { {texts: fields["texts"].map { it.merge("text" => fields["glossary"].sole["japanese"]) }} }
    answered ask

    assert_equal "前掛け", fresh.draft_edition("ja").blocks.sole.body.to_plain_text
  end

  test "asking twice sends one request" do
    assert_kind_of Proposal, ask
    assert_equal ask, ask
    assert_equal [1, 1], [TranslationRequest.count, Proposal.count]
  end

  test "a text without words is not asked about, and one that is gone when its turn comes is refused" do
    write_catalan nil, [{kind: "gallery", photo_ids: [photos(:hill).id]}]
    assert_not ask
    assert_empty TranslationRequest.all

    @post = posts(:only_catalan)
    proposal = ask
    fresh.withdraw "ca", seen: fresh.newest_edition("ca").mark
    assert_equal "failed", answered(proposal).state
    assert_match(/ja no hi és/, request.incident.reason)
    assert_empty Fake::OpenRouterGateway.sent
  end

  test "the text that a translation comes from is not translated back from it" do
    assert_nil fresh.source_in_other_language("ca")
    assert_equal editions(:calcotada_ca), fresh.source_in_other_language("ja")
  end

  test "an error while the draft is written is reported, and the answer waits for a member" do
    proposal = ask
    broken = ->(*, payload) { raise "broken" if payload[:sql].start_with?("INSERT INTO \"editions\"") }
    assert_error_reported { ActiveSupport::Notifications.subscribed(broken, "sql.active_record") { answered proposal } }

    assert_equal ["done", nil, "not_written"], [proposal.reload.state, proposal.decision, request.stage]
    assert_equal 1, Fake::OpenRouterGateway.sent.size

    assert request.put_in_draft(proposal, seen: fresh.newest_edition("ja").mark, by: @anna)
    assert_equal "in_draft", request.stage
  end

  test "one that was asked for again and is then refused leaves no incident" do
    first = ask
    Fake::OpenRouterGateway.answers["translation"] = ->(_) {
      save "ca", "Un altre", []
      ask
      raise ApplicationGateway::Refused.because(:ai_declined)
    }
    assert_predicate answered(first), :discarded?
    assert_empty Incident.all
    assert_equal "working", request.stage
  end

  test "a record that is off limits for the assistant is not translated either" do
    stub_const Assistant, :OFF_LIMITS, [@post.class.name] do
      assert_raises(ArgumentError) { ask }
    end
    assert_empty TranslationRequest.all
  end

  test "one that was asked for again does not write, even when the source is again what it was" do
    first = ask
    Fake::OpenRouterGateway.answers["translation"] = ->(fields) {
      save "ca", "Un altre", []
      ask if Proposal.count == 1
      fresh.discard_draft "ca", seen: fresh.draft_edition("ca").mark
      {texts: fields["texts"].map { it.merge("text" => "訳") }}
    }
    assert_predicate answered(first), :discarded?
    assert_nil fresh.draft_edition("ja")
    assert_equal "working", request.stage
  end

  test "an answer that says what is live already makes no draft, and a member says whether it is up to date" do
    answered ask
    fresh.draft_edition("ja").publish(by: @anna)
    blocks = [{kind: "text", body: fresh.live_edition("ca").blocks.first.body.body.to_html}]
    save "ca", "Un altre", blocks
    live = fresh.live_edition("ja")
    Fake::OpenRouterGateway.answers["translation"] = {texts: live.texts.map { |name, text| {name:, text:} }}
    answered ask

    assert_nil fresh.draft_edition("ja")
    assert_predicate fresh.live_edition("ja"), :outdated?
    assert_equal "same_as_live", request.stage
    assert fresh.confirm_translation("ja", seen: live.mark, source: fresh.draft_edition("ca").reading)
    assert_nil request.stage
  end

  test "a worker that dies before the draft is written leaves work for the next one" do
    proposal = ask
    dies = ->(*, payload) { raise SignalException, "TERM" if payload[:sql].start_with?("INSERT INTO \"editions\"") }
    assert_raises(SignalException) { ActiveSupport::Notifications.subscribed(dies, "sql.active_record") { answered proposal } }
    assert_equal ["in_progress", "working"], [proposal.reload.state, request.stage]

    travel(11.minutes) { answered proposal }
    assert_equal "in_draft", request.stage
  end

  test "deleting the record deletes what was asked and answered" do
    @post = posts(:only_catalan)
    answered ask
    fresh.destroy!

    assert_empty TranslationRequest.all
    assert_empty Proposal.all
  end

  test "an invented record asks with invented rows" do
    @post.update! test_data: true
    assert_equal [true, true], ask.then { [it.test_data, it.record.test_data] }
  end

  private

  def fresh = @post.class.find(@post.id)
  def request = TranslationRequest.find_by!(owner: @post)
  def ask(language = "ja") = fresh.ask_for_translation(language, seen: fresh.newest_edition(language)&.mark, by: @anna)
  def answered(proposal) = Proposal.find(proposal.id).tap(&:carry_out).reload
  def save(language, title, blocks = []) = fresh.save_draft(language, seen: fresh.newest_edition(language)&.mark, by: members(:bernat), title:, blocks:)
  def write_catalan(title, blocks = [{kind: "text", body: "<p>Vine!</p>"}]) = save("ca", title, blocks)

  # The block gets each text and gives its translation.
  def answers(&translate) = Fake::OpenRouterGateway.answers["translation"] = ->(fields) { {texts: fields["texts"].map { |text| {name: text["name"], text: translate.call(text)} }} }
end
