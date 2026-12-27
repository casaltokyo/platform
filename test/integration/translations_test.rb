require "test_helper"

class TranslationsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @post = posts(:calcotada)
    sign_in members(:anna)
  end

  test "asking leads back to the editor, which waits and then says that the draft is there" do
    ask
    assert_redirected_to gestio_post_text_path(@post, "ja")
    follow_redirect!
    assert_select "#translation-ja [data-controller=wait][data-wait-url-value='#{translation_path}']", /està fent la traducció/
    assert_select "#ask-translation-ja", 0
    get translation_path
    assert_response :no_content

    work
    get translation_path
    assert_select "turbo-stream[target=translation-ja] a[href='#{gestio_post_text_path(@post, "ja")}']", "Obre-la"
    assert_select "turbo-stream[target=translate-ja]", 0

    patch gestio_post_text_path(@post, "ca"), params: {seen: editions(:calcotada_ca).mark, title: "Calçotada nova"}
    assert_select "turbo-stream[target=states-ja]"
    assert_select "turbo-stream[target=translate-ja]", 0

    get gestio_post_text_path(@post, "ja")
    assert_select "#translation-ja", /ja és a l'esborrany/
    assert_select "#translation-ja a", 0
    assert_select "#ask-translation-ja"
    assert_select "#text-ja input[name=title][value='[Japanese] Calçotada']"
    get "/ja#{@post.path}"
    assert_select "h1", "カルソッツパーティー"
  end

  test "the button is in the language that is translated, and warns only when there is a draft" do
    get gestio_post_text_path(@post, "ja")
    assert_select "#ask-translation-ja", "Tradueix el text en Català amb l'assistent"
    assert_select "#ask-translation-ja[data-turbo-confirm]", 0
    assert_select "#ask-translation-ca", 0

    patch gestio_post_text_path(@post, "ja"), params: {seen: editions(:calcotada_ja).mark, title: "下書き"}
    assert_select "turbo-stream[target=translate-ja] #ask-translation-ja[data-turbo-confirm*='substituirà']"
    get gestio_post_text_path(@post, "ja")
    assert_select "#ask-translation-ja[data-turbo-confirm*='substituirà']"
  end

  test "there is no button on the server while the key is missing" do
    [{}, {openrouter_api_key: "key"}].each do |keys|
      on_the_server(**keys) { get gestio_post_text_path(@post, "ja") }
      assert_select "#text-ja"
      assert_select "#ask-translation-ja", keys.size
    end
  end

  test "whoever asks over a text that somebody else has changed is told, and nothing is asked" do
    seen = editions(:calcotada_ja).mark
    record.save_draft("ja", seen:, by: members(:bernat), title: "ベルナット", blocks: [])
    ask(seen:)

    assert_response :conflict
    assert_select "turbo-stream[target=status-ja]", /Bernat.* ha canviat/
    assert_empty Proposal.all
  end

  test "an answer that found another text waits, and a member puts it there or gives it up" do
    ask
    record.save_draft("ja", seen: editions(:calcotada_ja).mark, by: members(:bernat), title: "ベルナット", blocks: [])
    work
    get gestio_post_text_path(@post, "ja")
    asked_first = Proposal.sole.id
    assert_select "#translation-ja #replace-ja[data-turbo-confirm][formaction$='proposal=#{asked_first}']"
    assert_select "#text-ja input[name=title][value='ベルナット']"

    patch translation_path, params: {proposal: asked_first, seen: "another"}
    assert_response :conflict
    patch translation_path, params: {proposal: asked_first, seen: record.newest_edition("ja").mark}
    assert_redirected_to gestio_post_text_path(@post, "ja")
    assert_equal ["[Japanese] Calçotada", members(:anna)], record.draft_edition("ja").then { [it.title, it.saved_by] }

    patch translation_path, params: {proposal: asked_first, seen: record.newest_edition("ja").mark}
    assert_equal "No s'ha pogut fer: l'altre text ha canviat, o algú ja ha decidit què fer amb aquesta traducció.", flash[:alert]
  end

  test "a page opened before the translation was asked for again does not decide about the new one" do
    ask
    record.save_draft("ja", seen: editions(:calcotada_ja).mark, by: members(:bernat), title: "ベルナット", blocks: [])
    work
    on_screen = Proposal.sole.id
    seen = record.newest_edition("ja").mark
    ask seen: seen
    record.save_draft("ja", seen:, by: members(:bernat), title: "二度目", blocks: [])
    work

    delete translation_path, params: {proposal: on_screen}
    patch translation_path, params: {proposal: on_screen, seen: record.newest_edition("ja").mark}
    assert_equal [2, "waiting"], [Proposal.count, TranslationRequest.sole.stage]
    assert_equal "二度目", record.draft_edition("ja").title
  end

  test "a translation is given up, and what was written stays" do
    ask
    record.save_draft("ja", seen: editions(:calcotada_ja).mark, by: members(:bernat), title: "ベルナット", blocks: [])
    work
    delete translation_path, params: {proposal: Proposal.sole.id}

    assert_equal ["discarded", "ベルナット"], [Proposal.sole.decision, record.draft_edition("ja").title]
    follow_redirect!
    assert_select "#translation-ja"
    assert_select "#translation-ja [data-stage]", 0
  end

  test "a source that changed meanwhile is told, and asking again is one button away" do
    ask
    Fake::OpenRouterGateway.answers["translation"] = ->(fields) {
      record.save_draft("ca", seen: editions(:calcotada_ca).mark, by: members(:bernat), title: "Nou", blocks: [])
      {texts: fields["texts"]}
    }
    work
    get translation_path

    assert_select "turbo-stream[target=translation-ja]", /L'altre text ha canviat mentre/
    assert_select "turbo-stream[target=translate-ja] #ask-translation-ja"
    assert_nil record.draft_edition("ja")
  end

  test "an answer that says what is live already leads to the editor, where a member says that it is up to date" do
    record.save_draft("ca", seen: editions(:calcotada_ca).mark, by: members(:bernat), title: "Nou", blocks: editions(:calcotada_ca).contents_with(editions(:calcotada_ca).texts)[:blocks])
    Fake::OpenRouterGateway.answers["translation"] = {texts: editions(:calcotada_ja).texts.map { |name, text| {name:, text:} }}
    ask
    work
    get translation_path
    assert_select "turbo-stream[target=translation-ja] a", "Obre-la"

    get gestio_post_text_path(@post, "ja")
    assert_select "#translation-ja [data-stage=same_as_live]"
    assert_select "#translation-ja a", 0
    assert_select "#up-to-date-ja"

    patch gestio_post_text_path(@post, "ca"), params: {seen: record.newest_edition("ca").mark, title: "Un altre"}
    assert_select "turbo-stream[target=translation-ja]"
    assert_select "turbo-stream[target=translation-ja] [data-stage]", 0
  end

  test "a source that changes while its translation waits takes the offer away from the screen" do
    ask
    record.save_draft("ja", seen: editions(:calcotada_ja).mark, by: members(:bernat), title: "ベルナット", blocks: [])
    work
    assert_equal "waiting", TranslationRequest.sole.stage

    patch gestio_post_text_path(@post, "ca"), params: {seen: editions(:calcotada_ca).mark, title: "Calçotada nova"}
    assert_select "turbo-stream[target=translation-ja] [data-stage=outdated]"
    assert_select "turbo-stream[target=translation-ja] #replace-ja", 0

    texts = editions(:calcotada_ca).texts
    patch gestio_post_text_path(@post, "ca"), params: {seen: record.newest_edition("ca").mark, title: texts["title"],
                                                       blocks: {Block.new_id => {kind: "text", body: texts.except("title").values.sole}}}
    assert_select "turbo-stream[target=translation-ja] #replace-ja"
  end

  test "to put a translation there asks first, also when there is no draft yet: one can be saved while the page is open" do
    ask
    record.save_draft("ja", seen: editions(:calcotada_ja).mark, by: members(:bernat), title: "ベルナット", blocks: [{kind: "text", body: "<p>訳</p>"}]).publish by: members(:bernat)
    work
    get gestio_post_text_path(@post, "ja")
    assert_nil record.draft_edition("ja")
    assert_select "#replace-ja[data-turbo-confirm*='Si ja n\\'hi ha un']"
  end

  test "a translation that could not be made says why" do
    Fake::OpenRouterGateway.fail_with ApplicationGateway::Refused.because(:ai_declined)
    ask
    work
    get gestio_post_text_path(@post, "ja")

    assert_select "#translation-ja [data-stage=failed]", /no ha pogut fer la traducció. L'assistent no ha volgut respondre/

    Incident.sole.close
    get gestio_post_text_path(@post, "ja")
    assert_select "#ask-translation-ja"
    assert_select "#translation-ja [data-stage]", 0
    assert_select "#ask-translation-ja"
  end

  test "a text without words is not asked about" do
    record.save_draft("ca", seen: editions(:calcotada_ca).mark, by: nil, title: "", blocks: [])
    ask

    assert_equal "No hi ha cap text per traduir.", flash[:alert]
  end

  test "every kind of record with texts has the button, except the legal texts" do
    (RecordWithTexts::KINDS - [LegalText]).each do |model|
      record = model.with_live_edition("ca").first
      get polymorphic_path([:gestio, record, :text], language: "ja")
      assert_select "#ask-translation-ja"
      ask record, seen: record.newest_edition("ja")&.mark
      assert_equal "working", record.translation_requests.sole.stage
    end
  end

  test "a participant and a visitor cannot ask" do
    sign_in identities(:carla)
    ask
    assert_response :not_found
    reset!
    ask
    assert_response :unauthorized
    assert_empty TranslationRequest.all
  end

  private

  def record = Post.find(@post.id)
  def translation_path(record = @post) = polymorphic_path([:gestio, record, :text, :translation], text_language: "ja")
  def ask(record = @post, seen: editions(:calcotada_ja).mark) = post(translation_path(record), params: {seen:, title: "", _method: "post"})
  def work = perform_enqueued_jobs(only: ProposalJob)
end
