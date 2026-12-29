require "test_helper"

class LegalTextsTest < ActionDispatch::IntegrationTest
  setup do
    LegalText.write_missing
    sign_in members(:anna)
  end

  test "the four pages are linked from the footer in both languages once they are published" do
    get root_path
    assert_select "footer a[href='/devolucions']", 0

    LegalText.all.select(&:has_page?).each { |text| %w[ja ca].each { publish text, it } }
    # That one is published in the fixtures, which tell nothing to the menu.
    MenuEntry.refresh "/privacitat"

    {"" => :ca, "/ja" => :ja}.each do |start, language|
      get "#{start}/"
      links = css_select("footer > ul a").to_h { [it["href"], it.text.strip] }
      assert_equal %w[privacitat avis-legal devolucions fotos-de-les-activitats].map { "#{start}/#{it}" }, links.keys
      links.each do |address, name|
        get address
        assert_response :success
        assert_select "h1", name
        assert_no_match(/\[[^\]]+\]/, css_select("article").text)
      end
    end
  end

  test "the page about photos brings the form, in a frame, and with a link for a browser without it" do
    text = LegalText.photos.sole
    publish text, "ca"
    get text.path

    assert_select "turbo-frame#photo_refusal[loading=lazy][src='#{new_photo_refusal_path}'] a[href='#{new_photo_refusal_path}']"
    assert_select "form", 0
    get "/privacitat"
    assert_select "turbo-frame", 0
  end

  test "the list says what is missing in each text" do
    RegisteredAddress.delete_all
    LegalText.follow_files
    get gestio_legal_texts_path

    assert_equal 13, css_select("main li h3").size
    assert_select "##{ActionView::RecordIdentifier.dom_id LegalText.legal_notice.sole}", /Hi falta: «persona responsable de les vendes», «adreça registrada», «telèfon» i «horari d'atenció»\./
    assert_select "##{ActionView::RecordIdentifier.dom_id LegalText.data_abroad.sole}", text: /Hi falta/, count: 0
  end

  test "the editor does not publish a text with a gap, says which, and keeps what was written" do
    text = LegalText.refunds.sole
    draft = text.newest_edition("ja")
    get gestio_legal_text_text_path(text, "ja")
    assert_select "#status-ja", /Hi falta: «data d'aprovació»/
    assert_select "#settings, button[id^=withdraw]", 0

    patch gestio_legal_text_text_publication_path(text, text_language: "ja"), params: sent(draft, "<p>[data d'aprovació]</p>")
    assert_response :unprocessable_content
    assert_select "[role=alert]", /No s'ha publicat/
    assert_select "p.text-red-900", /Hi falta: «data d'aprovació»/
    assert_predicate draft.reload, :draft?

    patch gestio_legal_text_text_publication_path(text, text_language: "ja"), params: sent(draft, "<p>2027年1月1日</p>")
    assert_redirected_to gestio_legal_text_text_path(text, "ja")
    assert_predicate draft.reload, :live?
  end

  test "a sentence is published without a page" do
    text = legal_texts(:places_full)
    draft = text.newest_edition("ca").tap { it.update_columns state: "draft", published_at: nil }
    get gestio_legal_text_text_path(text, "ca")
    assert_select "a[href*=esborrany]", 0
    assert_select "[data-holds=text]"
    assert_select "[formaction='#{gestio_legal_text_text_publication_path(text, text_language: "ca")}'][data-publishes]"
    patch gestio_legal_text_text_publication_path(text, text_language: "ca"), params: sent(draft, "")
    assert_response :unprocessable_content
    assert_includes response.body, "Falta el text: el formulari sortiria sense la frase."
    patch gestio_legal_text_text_publication_path(text, text_language: "ca"), params: sent(draft, "<p>Us tornem [import] ¥.</p>")
    follow_redirect!

    assert_select "[role=status]", "Publicat. Els formularis i els correus ja fan servir aquest text."
    get sitemap_path
    assert_response :success
    assert_not text.reload.visible?
  end

  test "the assistant does not translate a legal text" do
    [legal_texts(:privacy), LegalText.places_full.sole].each do |text|
      %w[ca ja].each do |language|
        get gestio_legal_text_text_path(text, language)
        assert_select "#text-#{language}"
        assert_select "[id^=ask-translation]", 0
        post gestio_legal_text_text_translation_path(text, text_language: language), params: {seen: text.newest_edition(language).mark}
        assert_equal "No hi ha cap text per traduir.", flash[:alert]
      end
    end
    assert_empty TranslationRequest.all
  end

  test "a text that is published is not taken off the site" do
    text = legal_texts(:privacy)
    delete gestio_legal_text_text_publication_path(text, text_language: "ca", live: text.live_edition("ca").mark)

    assert_match(/no es poden retirar/, flash[:alert])
    assert text.reload.visible?
  end

  test "a member looks at the draft of a page before it is published" do
    get legal_text_preview_path(legal_text_id: LegalText.legal_notice.sole)

    assert_select "h1", "Avís legal de venda en línia"
    assert_select "table tr", 16
  end

  class SampleFormsController < Open::BaseController
    def show = render(partial: "open/consents/fields", locals: {questions:})

    def create
      head Consent.give(Contact.for("nova@example.com", name: "Nova"), questions, answer: params[:consent], form: "sample") ? :created : :unprocessable_content
    end

    private

    def questions = Consent.missing(:data_abroad, :confirmation_by_email)
  end

  test "a form shows one empty box for its sentences, and what it sends says what was read" do
    with_routing do |routes|
      routes.draw { resource :sample, only: %i[show create], controller: "legal_texts_test/sample_forms" }
      get "/sample"
      assert_select "input[type=checkbox][required]:not([checked])", 1
      assert_select "#consent-text > div", 2
      assert_select "a[href='/privacitat']", "política de privacitat"

      both = css_select("input[name=consent]").sole["value"]
      ["", both.split.first(2).join(" ")].each do |consent|
        post "/sample", params: {consent:}
        assert_response :unprocessable_content
      end
      post "/sample", params: {consent: both}
      assert_response :created
    end
    assert_equal({editions(:data_abroad_ca) => editions(:privacy_ca), editions(:confirmation_by_email_ca) => nil}, Consent.all.to_h { [it.edition, it.policy_edition] })
  end

  private

  def sent(draft, body) = {seen: draft.reload.mark, title: draft.title, blocks: {draft.blocks.sole.id => {kind: "text", body:}}}

  def publish(text, language)
    edition = text.newest_edition(language)
    return if edition.live?

    body = edition.blocks.sole.body.body.to_html.gsub(Edition::GAP, "x")
    assert text.save_draft(language, seen: edition.mark, by: nil, title: edition.title, blocks: [{kind: "text", body:}]).publish(by: nil)
  end
end
