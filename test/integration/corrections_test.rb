require "test_helper"
require "support/query_count"
require "support/sample_corrections"

class CorrectionsTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier
  include QueryCount
  include SampleCorrections

  setup do
    sign_in members(:anna)
    bring posts: [old_post("a", "Festa de prova", paragraph("Un dinà i un sopà"), translationId: "a"), old_post("b", "例の祭り", paragraph("会場は例町です。"), language: "ja", translationId: "a")]
    @dinner, @supper, @place = found(of("a"), finding("dinà", "dinar"), finding("sopà", "sopar"),
      finding("例町", "見本町", language: "ja", kind: "place", reason: "The hall is in Sample Town", old_meaning: "Example Town", new_meaning: "Sample Town"))
  end

  test "the list shows English for Japanese, with the original closed, and the facts first" do
    get gestio_corrections_path

    assert_equal [@place, @dinner, @supper].map { dom_id it }, css_select("#to-approve turbo-frame").pluck("id")
    assert_select "##{dom_id(@place)}" do
      assert_select "> p del", "Example Town"
      assert_select "> p ins", "Sample Town"
      assert_select "> p[lang=en].text-sm", "The hall is in Sample Town"
      assert_select "details:not([open]) p[lang=ja]", "例町 → 見本町"
    end
    assert_select "##{dom_id(@dinner)} > p del", "dinà"
    outside = css_select("main").first.tap { |main| main.css("details").each(&:remove) }
    assert_no_match Correction::JAPANESE, outside.text
    assert_select "#unread", 0
  end

  test "the approval publishes all but what was refused, and the page says it" do
    post gestio_correction_refusal_path(@supper), params: {seen: @supper.mark}
    assert_redirected_to gestio_correction_path(@supper)
    follow_redirect!
    assert_select "turbo-frame##{dom_id(@supper)}", /Rebutjada/

    approve
    assert_equal "S'han publicat 2 textos.", flash[:notice]
    assert_nil flash[:alert]
    assert_equal ["<p>Un dinar i un sopà</p>", "<p>会場は見本町です。</p>"], [body(live("a")), body(live("a", "ja"))]
    follow_redirect!
    assert_select "#to-approve", 0
    assert_select "main form", 0

    get gestio_decided_corrections_path
    assert_select "main li h2", 3
    assert_select "main li", /Anna Prova/
  end

  test "one can be changed, and then the changed words are published" do
    get edit_gestio_correction_path(@dinner)
    assert_select "input[name='corrections[]']", 0
    patch gestio_correction_path(@dinner), params: {seen: css_select("input[name=seen]").sole["value"], correction: {new_words: "àpat"}}
    follow_redirect!
    assert_select "input[name='corrections[]'][form=approval][value='#{@dinner.reload.mark}']"
    approve

    assert_equal "<p>Un àpat i un sopar</p>", body(live("a"))
  end

  test "a change that touches more than the words is refused, with what was typed" do
    patch gestio_correction_path(@dinner), params: {seen: @dinner.mark, correction: {new_words: "<h2>àpat</h2>"}}

    assert_response :unprocessable_content
    assert_select "[role=alert]", /només poden canviar les paraules/
    assert_select "textarea", /<h2>àpat/
    assert_equal "dinar", @dinner.reload.new_words
  end

  test "the change of one in Japanese asks for its meaning too" do
    get edit_gestio_correction_path(@place)
    assert_select "textarea[name='correction[new_meaning]']", "Sample Town"
    patch gestio_correction_path(@place), params: {seen: @place.mark, correction: {new_words: "試町", new_meaning: ""}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /falta què vol dir en anglès/
  end

  test "a press on what somebody else changed does nothing and says so" do
    seen = @dinner.mark
    @dinner.reword seen:, new_words: "àpat"
    post gestio_correction_refusal_path(@dinner), params: {seen:}

    assert_response :conflict
    assert_select "##{dom_id(@dinner)} [role=alert]", /Mentrestant/
    assert_select "##{dom_id(@dinner)} ins", "àpat"
    assert_predicate @dinner.reload, :waiting?
  end

  test "one that cannot come back says why" do
    @dinner.refuse seen: @dinner.mark, by: members(:anna)
    found of("a"), finding("Un dinà", "Un dinar")
    delete gestio_correction_refusal_path(@dinner), params: {seen: @dinner.mark}

    assert_response :conflict
    assert_select "[role=alert]", /Una altra correcció canvia les mateixes paraules/
  end

  test "one whose text was changed is outside the approval, and can go back to the list" do
    write_here(of("a"), "Una altra", body: "<p>Un dinà nou</p>").publish(by: nil)
    get gestio_corrections_path

    assert_equal [@dinner, @supper].map { dom_id it }, css_select("#left-out turbo-frame").pluck("id")
    assert_select "#left-out input[name='corrections[]']", 0
    assert_select "#unread", /1 text/
    assert_select "##{dom_id(@supper)} form", 1
    form = css_select("##{dom_id(@dinner)} form").first
    post form["action"], params: {seen: form.at_css("input[name=seen]")["value"]}
    approve

    assert_equal "<p>Un dinar nou</p>", body(live("a"))
  end

  test "a new text without corrections goes out with the others" do
    import posts: [old_post("nou", "Arriba tard")]
    found of("nou")
    get gestio_corrections_path
    assert_select "#new-texts li", /Arriba tard/
    approve

    assert_equal "Arriba tard", live("nou").title
  end

  test "a text that cannot be published is named" do
    import posts: [old_post("nou", "Arriba tard")]
    of("nou").draft_edition("ca").blocks.create!(type: "Block::Button", position: 1, label: "Sense enllaç")
    found of("nou")
    approve

    assert_match(/continua a la llista.*«Arriba tard»/, flash[:alert])
  end

  test "more records do not need more queries" do
    get gestio_corrections_path
    before = queries { get gestio_corrections_path }
    bring posts: 6.times.map { old_post("p#{it}", "Prova #{it}", paragraph("Un dinà")) }
    6.times { found of("p#{it}"), finding("dinà", "dinar") }

    assert_operator queries { get gestio_corrections_path }, :<=, before + 2
    assert_select "#to-approve article", 6
  end

  test "whoever is not of the board gets nothing" do
    sign_in identities(:carla)
    get gestio_corrections_path
    assert_response :not_found
  end

  private

  # As a browser sends it: with every field of the page that belongs to the form.
  def approve
    get gestio_corrections_path
    post gestio_corrections_approval_path, params: css_select("input[form=approval]").group_by { it["name"].delete_suffix("[]") }.transform_values { |fields| fields.pluck("value") }
  end
end
