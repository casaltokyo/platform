require "test_helper"

class FirstContentTest < ActiveSupport::TestCase
  setup { @before = MenuEntry.in_order.map { [it.area, it.position, it.name_ca, it.name_ja, it.link] }.sort_by(&:to_s) }

  test "a new site has a home page in both languages, the menu and the footer" do
    empty
    FirstContent.create

    home = Page.home.sole
    assert_equal ["/", "La comunitat catalana\na Tòquio", "カザル\n東京カタルーニャ会"], [home.path, *%w[ca ja].map { home.live_edition(it).title }]
    assert_equal 10, home.live_edition("ca").blocks_in.size
    assert_equal home.live_edition("ca").blocks.map { [it.kind, it.hidden, it.column] }, home.live_edition("ja").blocks.map { [it.kind, it.hidden, it.column] }
    assert_equal @before, MenuEntry.all.map { [it.area, it.position, it.name_ca, it.name_ja, it.link] }.sort_by(&:to_s)
    assert_equal ["Patufets"], MenuEntry.where.not(parent_id: nil).map { it.parent.name_ca }.uniq
    assert MenuEntry.find_by!(link: "/").leads_somewhere?
  end

  test "what leads to a page of the site is hidden until that page exists" do
    empty
    FirstContent.create

    outside, ours = Block::Button.all.partition { it.link.start_with?("http") }
    assert_equal [6, 14], [outside, ours].map(&:size)
    assert_equal [[false], ["/contacte"]], [outside.map(&:hidden).uniq, ours.reject(&:hidden).map(&:link).uniq]
    texts = Page.home.sole.live_editions.flat_map(&:shown_blocks).grep(Block::Text)
    assert_equal 22, texts.size
    assert_equal ["/calendari"], texts.flat_map { Nokogiri::HTML5.fragment(it.body.to_s).css("a[href^='/']").pluck("href") }.uniq
  end

  test "the home page of the file can be put in the place of the one there is" do
    before = %w[ca ja].map { pages(:home).live_edition(it) }
    2.times { FirstContent.write_home }

    home = Page.home.sole
    after = %w[ca ja].map { home.live_edition(it) }
    assert_equal [10, 10], after.map { it.blocks_in.size }
    assert_equal %w[archived archived], before.map { it.reload.state }
    assert_equal 4, home.editions.count
    assert_not after.last.outdated?
  end

  test "the home page is not replaced while somebody has a draft of it" do
    home = pages(:home)
    home.save_draft("ja", seen: home.newest_edition("ja").mark, by: members(:anna), title: "下書き", blocks: [])

    assert_no_difference(-> { Edition.count }) { assert_raises(RuntimeError) { FirstContent.write_home } }
    assert_equal "下書き", home.reload.draft_edition("ja").title
  end

  test "the page to write to the Casal is made where it is missing, and is not hidden or deleted" do
    assert_not menu_entries(:contacte).leads_somewhere?
    FirstContent.create

    page = Page.contact.sole
    assert_equal ["/contacte", "Contacta amb el Casal", "カザルに連絡する"], [page.path, *%w[ca ja].map { page.live_edition(it).title }]
    assert menu_entries(:contacte).reload.leads_somewhere?
    assert_not page.update(hidden_at: Time.current)
    assert_match(/formulari/, page.errors[:hidden_at].sole)
    assert_not page.reload.destroy
  end

  test "a page that the board has already at that address keeps its words and gets the form" do
    page = Page.create!
    page.save_draft("ca", seen: nil, by: members(:anna), title: "Escriu-nos", blocks: [{kind: "text", body: "<p>Hola</p>"}]).publish(by: members(:anna))
    page.reload.move_to("/contacte")
    page.update! hidden_at: Time.current

    assert_no_difference(-> { Page.count }) { FirstContent.create }
    assert_equal page, Page.contact.sole
    assert_nil page.reload.hidden_at
    assert_equal ["Escriu-nos"], page.live_editions.map(&:title)
  end

  test "what the board changed or took out stays so" do
    FirstContent.create
    menu_entries(:inici).update! name_ca: "Portada"
    menu_entries(:donatius).destroy!

    assert_no_difference [-> { Page.count }, -> { MenuEntry.count }, -> { Edition.count }] do
      FirstContent.create
    end
    assert_equal "Portada", menu_entries(:inici).reload.name_ca
  end

  test "preparing the database writes it" do
    require "rake"
    Rails.application.load_tasks unless Rake::Task.task_defined?("db:prepare")
    empty
    Rake::Task["db:prepare"].actions.last.call

    assert Page.home.exists?
  end

  private

  def empty
    [MenuEntry, Address, Block, Edition, Page].each { |model| model.connection.disable_referential_integrity { model.delete_all } }
  end
end
