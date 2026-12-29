require "test_helper"

class BlockTest < ActiveSupport::TestCase
  setup do
    @post, @anna = posts(:calcotada), members(:anna)
    @text = {kind: "text", body: "<p>Hola</p>"}
  end

  test "blocks inside others are saved, moved, taken out and deleted with the one that holds them" do
    band = {id: Block.new_id, kind: "band", title: "Secció", columns: [[@text, {id: Block.new_id, kind: "columns", count: "3", columns: [[], [@text.merge(id: Block.new_id)], [@text]]}]]}
    draft = write([band, {kind: "button", label: "Vine", link: "/contacte"}])
    assert_equal [["band", ["text", ["columns", [], ["text"], ["text"], []]]], "button"], outline(draft)
    columns = band[:columns][0][1]

    draft = write([columns[:columns][1][0], band.merge(columns: [[]])])
    assert_equal ["text", ["band", []]], outline(draft)
    assert_equal 2, Block.where(edition: draft).count
  end

  test "a copy keeps what is inside, under identifiers of its own" do
    write([{kind: "columns", count: "2", columns: [[@text], [@text]]}]).publish(by: @anna)
    copy = @post.duplicate(by: @anna).draft_edition("ca")

    assert_equal [["columns", ["text"], ["text"], [], []]], outline(copy)
    assert_empty copy.blocks.map(&:id) & @post.live_edition("ca").blocks.map(&:id)
  end

  test "a section made for the activities is not shown while their part is off, also with its list in a column" do
    list = {kind: "list", source: "activities", count: "4"}
    shown = -> { it.blocks_in.map(&:shown?) }
    draft = write([band_with(list), band_with({kind: "columns", count: "2", columns: [[list], []]}), band_with(@text, list.merge(hidden: true)),
      band_with({kind: "columns", count: "2", columns: [[list], [@text]]}),
      band_with({kind: "columns", count: "2", columns: [[list.merge(hidden: true)], []]}), band_with(list.merge(source: "activities_and_posts"))])
    assert_equal [true] * 6, shown.call(draft)

    parts(:activities).switch_off
    assert_equal [false, false, true, true, true, true], shown.call(Edition.find(draft.id))
  end

  test "a kind that another cannot hold is refused" do
    assert_raises(ArgumentError) { write([{kind: "columns", columns: [[{kind: "band"}]]}]) }
    assert_raises(ArgumentError) { write([{kind: "band", columns: [[{kind: "band"}]]}]) }
    assert_raises(ArgumentError) { write([{kind: "text", body: "", columns: [[@text]]}]) }
    assert_raises(ArgumentError) { write([{kind: "band", columns: [[@text], [@text]]}]) }
    assert_raises(ArgumentError) { write([{kind: "columns", count: "4", columns: [[@text]] * 5}]) }
  end

  test "each change of a block is a new version, and none is not" do
    button = {id: Block.new_id, kind: "button", label: "Vine", link: "/contacte", colour: "black"}
    version = write([button]).version
    assert_equal version, write([button]).version
    assert_equal version + 1, write([button.merge(colour: "yellow")]).version
  end

  test "a link that somebody types becomes one that works" do
    {"www.example.com/a" => "https://www.example.com/a", "example.com" => "https://example.com", "hola@example.com" => "mailto:hola@example.com", " /contacte " => "/contacte",
     "https://example.com/x" => "https://example.com/x", "tel:117" => "tel:117", "contacte" => "contacte", "" => nil}.each do |typed, link|
      assert_equal [link], [Block::Button.new(link: typed).link], typed
    end
  end

  test "a page can have a link to a place of its own" do
    assert_predicate write([{kind: "text", body: "<p><a href='#inscripcio'>Vine</a></p>"}]), :ready_to_publish?
  end

  test "publishing says which blocks miss something, and a hidden one may" do
    draft = write([{kind: "button", label: "", link: "javascript:alert(1)"}, {kind: "video", link: "https://example.com/film"}, {kind: "picture", link: "contacte"}])

    assert_not draft.publish(by: @anna)
    assert_equal [%i[link label], %i[link], %i[link]], draft.blocks.map { it.errors.attribute_names }
    assert_equal "Calçotada", Post.find(@post.id).live_edition("ca").title

    draft = write([{kind: "button", label: "", link: "contacte", hidden: true}])
    assert draft.publish(by: @anna)

    draft = write([{kind: "video", link: "https://example.com/film", hidden: true}, {kind: "band", hidden: true, columns: [[{kind: "columns", columns: [[{kind: "button", label: ""}], [{kind: "video", link: "https://example.com/film"}]]}]]}])
    assert draft.publish(by: @anna)

    columns = {kind: "columns", count: "2", columns: [[], [], [{kind: "button", label: ""}]]}
    assert write([columns]).publish(by: @anna)
    assert_not write([columns.merge(count: "3")]).publish(by: @anna)
  end

  test "a choice that was never made says the same as the first one" do
    band = {id: Block.new_id, kind: "band", title: "Secció"}
    draft = write([band])
    assert draft.says?(title: "Calçotada", blocks: [band.merge(colour: "white", photo_id: "")])
    assert_not draft.says?(title: "Calçotada", blocks: [band.merge(colour: "navy")])
  end

  test "the buttons that come first in a section stand beside its title, when it has one" do
    button = {kind: "button", label: "Vine", link: "/blog"}
    first, untitled = write([band_with(button, button.merge(hidden: true), button, @text, button), {kind: "band", columns: [[button, @text]]}]).blocks_in

    assert_equal [%w[button button], %w[text button]], [first.beside_title, first.below_title].map { it.map(&:kind) }
    assert_equal [[], %w[button text]], [untitled.beside_title, untitled.below_title].map { it.map(&:kind) }
  end

  test "a photo that may not be chosen is in no text and no list" do
    draft = write([{kind: "picture", photo_id: photos(:hill).id}])
    assert_equal [photos(:hill)], draft.blocks.first.photos
    @post.update! poster: photos(:hill)

    Photo.where(id: photos(:hill).id).update_all held_at: Time.current
    assert_empty Edition.find(draft.id).blocks.first.photos
    assert_nil Post.find(@post.id).picture
  end

  test "a video of YouTube or Vimeo is found in any form of its address" do
    youtube, vimeo = "https://www.youtube-nocookie.com/embed/abc_efghi-k?autoplay=1", "https://player.vimeo.com/video/123?autoplay=1&dnt=1"
    {"https://www.youtube.com/watch?v=abc_efghi-k&t=3" => youtube, "https://www.youtube.com/watch?list=x&v=abc_efghi-k" => youtube, "youtu.be/abc_efghi-k?si=x" => youtube, "https://m.youtube.com/shorts/abc_efghi-k" => youtube,
     "https://vimeo.com/123" => vimeo, "https://player.vimeo.com/video/123" => vimeo, "https://vimeo.com/123/ab12" => "#{vimeo}&h=ab12", "https://vimeo.com/123?share=copy&h=ab12" => "#{vimeo}&h=ab12",
     "https://www.youtube.com/@casal" => nil, "https://example.com/youtu.be/abc_efghi-k" => nil, "https://vimeo.com.example.com/123" => nil}.each do |link, player|
      assert_equal [player], [Block::Video.new(link:).player], link
    end
  end

  test "columns that are not shown any more keep what they had" do
    draft = write([{kind: "columns", count: "2", columns: [[], [], [@text]]}])
    assert_predicate draft.blocks.first, :nothing_to_show?
    assert_equal 1, draft.blocks.first.inside(2).size
  end

  private

  def band_with(*blocks) = {kind: "band", title: "Properes activitats", columns: [blocks]}

  def write(blocks) = Post.find(@post.id).then { |post| post.save_draft("ca", seen: post.newest_edition("ca").mark, by: @anna, title: "Calçotada", blocks:) }.tap(&:load_texts)

  # The kinds, each one with a list for each place that it has inside.
  def outline(edition, blocks = edition.blocks_in)
    places = {"band" => 1, "columns" => 4}
    blocks.map { |block| places[block.kind] ? [block.kind, *Array.new(places[block.kind]) { outline edition, block.inside(it) }] : block.kind }
  end
end
