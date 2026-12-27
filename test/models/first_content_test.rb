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

  test "the home page of a new site leads nowhere that does not exist" do
    empty
    FirstContent.create

    links = Page.home.sole.live_editions.flat_map(&:blocks).select { it.is_a?(Block::Button) && it.shown? }.map(&:link)
    assert_empty links
    assert_equal 14, Block::Button.count
  end

  test "what the board changed or took out stays so" do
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
