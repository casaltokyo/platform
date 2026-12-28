require "test_helper"

class EditionTest < ActiveSupport::TestCase
  setup do
    @post, @anna = posts(:calcotada), members(:anna)
    EdgePurge.delete_all
  end

  test "publishing makes the draft live, archives the one before and purges the post and the lists" do
    draft = write("Calçotada nova", "<p>Nou</p>")
    assert_empty EdgePurge.all
    assert_equal "Calçotada", post.live_edition("ca").title

    assert draft.publish(by: @anna)
    assert_equal "Calçotada nova", post.live_edition("ca").title
    assert_equal @anna, draft.published_by
    assert editions(:calcotada_ca).archived?
    assert_equal @post.purge_tags.sort, EdgePurge.pluck(:tag).sort
    assert_equal 2, @post.purge_tags.size
  end

  test "publishing a page of the menu again leaves the other pages stored" do
    about = pages(:about)
    MenuEntry.refresh about.path
    EdgePurge.delete_all
    about.save_draft("ca", seen: about.newest_edition("ca").mark, by: @anna, title: "Nosaltres", blocks: []).publish(by: @anna)

    assert_equal about.purge_tags.sort, EdgePurge.pluck(:tag).sort
    assert menu_entries(:footer_qui_som).reload.leads_somewhere?
    assert_equal "archived", editions(:about_ca).reload.state
  end

  test "publishing what is live already leaves it, and its translation up to date" do
    blocks = [{kind: "text", body: "<p>Nou</p>"}, {kind: "columns", count: "2", columns: [[{kind: "text", body: "<p>Dins</p>"}], []]}]
    write("Calçotada nova", blocks:).publish(by: @anna)
    live = post.live_edition("ca")
    post.confirm_translation("ja", seen: post.newest_edition("ja").mark, source: live.reading)
    EdgePurge.delete_all

    again = write("Calçotada nova", blocks:)
    assert_equal live, again
    assert again.publish(by: @anna)
    assert_equal [live.mark, live.published_at], post.live_edition("ca").then { [it.mark, it.published_at] }
    assert_not post.live_edition("ja").outdated?
    assert_empty EdgePurge.all

    # The same words in the other column.
    blocks.last[:columns].reverse!
    assert_predicate write("Calçotada nova", blocks:), :draft?
  end

  test "an earlier edition comes back as it was, and the draft stays" do
    write("Calçotada nova").publish(by: @anna)
    draft = write("A mig escriure")
    editions(:calcotada_ca).publish_again(by: @anna)

    assert_equal editions(:calcotada_ca), post.live_edition("ca")
    assert_equal ["Porta un davantal."], post.live_edition("ca").blocks.map { it.body.to_plain_text }
    assert_equal draft, post.draft_edition("ca")
    assert_equal 1, @post.editions.live.where(language: "ca").count
  end

  test "what was published never changes, and can be read by its identifier once archived" do
    live = editions(:calcotada_ca)
    write("Calçotada nova", "<p>Nou</p>").publish(by: @anna)

    assert_equal "<p>Porta un davantal.</p>", Edition.find(live.id).blocks.sole.html
    [live.reload, post.live_edition("ca")].each do |edition|
      assert_raises(ArgumentError) { edition.write(title: "x", blocks: [], by: @anna) }
      assert_raises(ActiveRecord::ReadOnlyRecord) { edition.update! title: "x" }
      assert_raises(ActiveRecord::ReadOnlyRecord) { edition.blocks.sole.update! body: "x" }
    end
  end

  test "a draft without a title is saved and not published" do
    draft = write("")

    assert_not draft.publish(by: @anna)
    assert_equal ["no pot estar en blanc"], draft.errors[:title]
    assert post.draft_edition("ca")
  end

  test "the second of two members to save is refused, and the work of the first stays" do
    seen = post.newest_edition("ca").mark
    write("De la primera", seen:)

    conflict = assert_raises(Edition::Conflict) { write("Del segon", seen:) }
    assert_equal "De la primera", conflict.edition.title
    assert_equal "De la primera", post.draft_edition("ca").title
  end

  test "a draft opened before somebody published or brought back another is refused" do
    draft = write("Esborrany")
    seen = draft.mark
    draft.publish(by: @anna)

    assert_raises(Edition::Conflict) { write("Tard", seen:) }
    assert_nil post.draft_edition("ca")
  end

  test "blocks are saved in the order they come, and those that are missing are deleted" do
    one, two = Array.new(2) { Block.new_id }
    draft = write("x", blocks: [text(one, "u"), text(two, "dos")])
    assert_equal %w[u dos], bodies(draft)

    draft = write("x", blocks: [text(two, "dos"), text(one, "u")])
    assert_equal %w[dos u], bodies(draft)

    draft = write("x", blocks: [text(one, "u")])
    assert_equal %w[u], bodies(draft)
    assert_not Block.exists?(two)
  end

  test "saving the same again is not a new version" do
    id = Block.new_id
    draft = write("x", blocks: [text(id, "<p>u</p>")])

    assert_no_difference(-> { draft.reload.version }) { write("x", blocks: [text(id, "<p>u</p>")]) }
    assert_difference(-> { draft.reload.version }, 1) { write("x", blocks: [text(id, "<p>dos</p>")]) }
  end

  test "a translation is outdated once the text it comes from changes, until somebody says that it is not" do
    japanese = editions(:calcotada_ja)
    assert_not japanese.outdated?

    draft = write("Calçotada nova")
    assert post.newest_edition("ja").outdated?
    draft.publish(by: @anna)
    assert post.newest_edition("ja").outdated?

    confirm post.newest_edition("ca").reading
    assert_not post.newest_edition("ja").outdated?
    assert_not post.newest_edition("ca").outdated?
  end

  test "a translation compared with a text that has changed since stays behind" do
    read = write("Calçotada nova").reading
    write("Més nova encara")

    assert_not confirm(read)
    assert post.newest_edition("ja").outdated?
  end

  test "a translation that somebody else has changed is not confirmed, nor a text that is not the one seen withdrawn" do
    seen = post.newest_edition("ja").mark
    live = post.live_edition("ca").mark
    write("Calçotada nova").publish(by: @anna)
    post.save_draft("ja", seen:, by: @anna, title: "Una altra", blocks: [])

    assert_raises(Edition::Conflict) { post.confirm_translation "ja", seen:, source: post.newest_edition("ca").reading }
    assert post.newest_edition("ja").outdated?
    assert_raises(Edition::Conflict) { post.withdraw "ca", seen: live }
    assert_equal "Calçotada nova", post.live_edition("ca").title
  end

  test "a translation whose source is gone is not confirmed" do
    source = write("Calçotada nova")
    confirm source.reading
    seen = post.newest_edition("ja").mark
    post.live_edition("ca").withdraw
    post.draft_edition("ca").discard

    assert_not post.confirm_translation("ja", seen:, source: source.reading)
  end

  test "a first translation is behind when its source changed while it was written" do
    @post = posts(:only_catalan)
    read = post.newest_edition("ca").reading
    write("Taller nou")
    draft = post.save_draft("ja", seen: nil, translated_from: read, by: @anna, title: "料理", blocks: [])

    assert draft.outdated?
  end

  test "a text written again after it was withdrawn is not a translation of its own translation" do
    editions(:calcotada_ca).withdraw
    draft = write("Calçotada nova")

    assert_nil draft.source
    assert post.newest_edition("ja").outdated?
    assert_not post.newest_edition("ca").outdated?
    copy = post.duplicate(by: @anna)
    assert_equal copy.newest_edition("ca"), copy.newest_edition("ja").source
  end

  test "a copy of a translation whose source was withdrawn has no source, and is still a translation" do
    editions(:calcotada_ca).withdraw

    copy = post.duplicate(by: @anna).newest_edition("ja")
    assert_nil copy.source_id
    assert_predicate copy, :translation?
    assert_not copy.outdated?
  end

  test "a save that is repeated because its answer was lost is no conflict, and somebody else's is" do
    seen = post.newest_edition("ca").mark
    save = ->(attempt, title) { post.save_draft("ca", seen:, attempt:, by: @anna, title:, blocks: []) }
    save.call "a", "Una"
    save.call "a", "Una i mitja"

    assert_equal "Una i mitja", post.draft_edition("ca").title
    assert_raises(Edition::Conflict) { save.call "b", "Altra" }
    assert_raises(Edition::Conflict) { save.call nil, "Altra" }
  end

  test "a draft that somebody else went on writing is not given up" do
    seen = write("Una").mark
    write("Dues")

    assert_raises(Edition::Conflict) { post.discard_draft("ca", seen:) }
    assert_equal "Dues", post.draft_edition("ca").title
  end

  test "publishing a corrected translation does not say that it is up to date" do
    write("Calçotada nova").publish(by: @anna)
    write("直しました", language: "ja").publish(by: @anna)

    assert post.newest_edition("ja").outdated?
  end

  test "a first text in the second language comes from the one that is there" do
    @post = posts(:only_catalan)
    draft = write("料理教室", language: "ja")

    assert_equal editions(:only_catalan_ca), draft.source
    assert_not draft.outdated?
    assert_equal [%w[Block::Text]], [editions(:only_catalan_ca).copy_to_translate("ja").blocks.map(&:type)]
  end

  test "a translation of a draft that is given up is behind the text that stays, and goes on being compared" do
    write("Calçotada nova")
    confirm post.newest_edition("ca").reading
    post.draft_edition("ca").discard

    assert_equal editions(:calcotada_ca), post.newest_edition("ja").source
    assert post.newest_edition("ja").outdated?
    assert_raises(ArgumentError) { post.live_edition("ca").discard }
  end

  test "a copy has the texts of both languages as drafts, an address of its own and nothing that visitors see" do
    @post.update! test_data: true
    copy = @post.duplicate(by: @anna)

    assert_equal %w[draft draft], copy.editions.map(&:state)
    assert_equal ["Porta un davantal."], bodies(copy.newest_edition("ca"))
    assert_equal "/blog/calcotada-2", copy.path
    assert_equal copy.newest_edition("ca"), copy.newest_edition("ja").source
    assert_not copy.newest_edition("ja").outdated?
    assert_not copy.visible?
    assert copy.test_data?
    assert_equal "Anna Prova", copy.author
    assert_not_equal @post.newest_edition("ca").blocks.ids, copy.newest_edition("ca").blocks.ids
  end

  test "a copy of the home page has its title on one line" do
    home = pages(:home)
    home.save_draft("ca", seen: home.newest_edition("ca").mark, by: @anna, title: "Una\nDues", blocks: [])

    assert_equal "Una Dues", home.duplicate(by: @anna).newest_edition("ca").title
  end

  test "a copy of a translation that is behind is behind too" do
    write("Calçotada nova")

    assert post.duplicate(by: @anna).newest_edition("ja").outdated?
  end

  test "a record takes its texts and addresses with it, also when one text comes from another" do
    block = blocks(:calcotada_ca)
    write("Calçotada nova").publish(by: @anna)

    assert post.destroy
    assert_empty Edition.where(owner_id: @post.id)
    assert_empty Address.where(owner_id: @post.id)
    assert_not Block.exists?(block.id)
  end

  test "a withdrawn text is no longer live, and purges" do
    editions(:calcotada_ja).withdraw

    assert_nil post.live_edition("ja")
    assert_equal "Calçotada", post.edition_for("ja").title
    assert_includes EdgePurge.pluck(:tag), Post.edge_tag("list")
  end

  test "the first words are those that visitors see, wherever they are" do
    edition = write("Amb seccions", blocks: [{kind: "text", body: "<p>Amagat</p>", hidden: true}, {kind: "columns", count: "2", columns: [[], [], [{kind: "text", body: "<p>Fora</p>"}]]},
      {kind: "band", colour: "navy", columns: [[{kind: "text", body: "<h2>Hola</h2><p>#{"paraula " * 40}</p>"}]]}])

    assert_match(/\AHola paraula .*paraula\.\.\.\z/, edition.summary)
    assert_operator edition.summary.size, :<=, 160
    assert_nil write("Sense text", blocks: []).summary
  end

  test "the first sentences of a text without a full stop are cut at a word" do
    opening = write("Llarg", "<p>#{"paraula " * 100}</p>").first_sentences(3)

    assert_match(/paraula\.\.\.\z/, opening)
    assert_operator opening.size, :<=, Edition::LONGEST_OPENING
    assert_equal "Un. Dos.", write("Curt", "<p>Un. Dos. Tres.</p>").first_sentences(2)
  end

  private

  def post = Post.find(@post.id)
  def confirm(source) = post.confirm_translation("ja", seen: post.newest_edition("ja").mark, source:)
  def text(id, body) = {id:, kind: "text", hidden: false, body:}
  def bodies(edition) = Edition.find(edition.id).blocks.map { it.body.to_plain_text }

  def write(title, body = "<p>x</p>", language: "ca", blocks: [text(Block.new_id, body)], seen: post.newest_edition(language)&.mark)
    post.save_draft(language, seen:, by: @anna, title:, blocks:)
  end
end
