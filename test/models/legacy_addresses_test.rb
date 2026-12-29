require "test_helper"

class LegacyAddressesTest < ActiveSupport::TestCase
  setup { @post = posts(:calcotada) }

  test "an old address leads to the record that has the new one, and goes with it when it moves" do
    write "/single-post/calçotada\t/blog/calcotada"
    assert_equal @post, Address.leading_from("/single-post/cal%C3%A7otada").owner
    assert_equal "wix", Address.leading_from("/single-post/calçotada").kind

    @post.move_to "/blog/calcotada-2026"
    assert_equal "/blog/calcotada-2026", Address.leading_from("/single-post/calçotada").destination
    assert_no_changes(-> { rows }) { write "/single-post/calçotada\t/blog/calcotada" }
  end

  test "one whose page does not exist yet waits, and is written once it does" do
    line = "/p\t/patufets"
    assert_equal %w[/p], write(line)
    assert_nil Address.leading_from("/p")

    page = Page.create!
    page.move_to "/patufets"
    assert_empty write(line)
    assert_equal page, Address.leading_from("/p").owner

    # A page that nobody has published leaves no address behind when it moves.
    page.move_to "/llar"
    assert_nil Address.find_by(path: "/patufets")
    assert_empty write(line)
    assert_equal page, Address.leading_from("/p").owner
  end

  test "the same list finds a page that was made after it was read" do
    list = nil
    write("/p\t/patufets") { list = it }
    Page.create!.move_to "/patufets"

    assert_empty list.write
    assert Address.leading_from("/p").owner
  end

  test "one that leads to a page of the application needs no record, also while its part is off" do
    parts(:activities).switch_off
    assert_empty write("/news\t/blog", "/calendari\t/activitats", "/schedule\t/")
    assert_equal %w[/blog /activitats], %w[/news /calendari].map { Address.leading_from(it).place }
    assert_equal pages(:home), Address.leading_from("/schedule").owner
  end

  test "everything below an address can lead to one place" do
    write "/so/*\t/blog", "/so/exacta\t/qui-som"

    %w[/so/abc /so/a/b /ja/so/abc].each { assert_equal "/blog", Address.leading_from(it).destination, it }
    assert_equal "/qui-som", Address.leading_from("/so/exacta").destination
    %w[/so /sou/abc /x/so/abc].each { assert_nil Address.leading_from(it), it }
  end

  test "what is only in Japanese is found only there" do
    write "/ja/single-post/x-1\t/blog/calcotada"

    assert_equal @post, Address.leading_from("/ja/single-post/x-1").owner
    assert_nil Address.leading_from("/single-post/x-1")
  end

  test "each start of the server writes them" do
    require "rake"
    Rails.application.load_tasks unless Rake::Task.task_defined?("db:prepare")
    Rake::Task["db:prepare"].actions.last.call

    assert_equal "/blog", Address.leading_from("/blog-feed.xml").place
  end

  test "an address that has another use here is left alone" do
    assert_no_changes(-> { rows }) { assert_empty write("/qui-som\t/blog/calcotada", "/calcotada2026\t/qui-som", "/blog\t/blog") }
  end

  test "an old address that is a page of the site now leads nowhere else, with no other line to write" do
    write "/calendari\t/activitats"
    assert_empty write("/calendari\t/calendari")
    assert_nil Address.leading_from("/calendari")
  end

  test "a new line changes where an old address leads" do
    write "/news\t/blog"
    write "/news\t/qui-som"
    assert_equal [pages(:about), nil], Address.find_by(path: "/news").then { [it.owner, it.place] }
  end

  test "an old address that is a page of the application now leads nowhere else, and those that lead to it follow" do
    2.times { write "/calendari\t/activitats", "/agenda\t/calendari" }
    assert_equal %w[/activitats /activitats], %w[/calendari /agenda].map { Address.leading_from(it).place }

    assert_empty write("/calendari\t/calendari", "/agenda\t/calendari")
    assert_nil Address.leading_from("/calendari")
    assert_equal "/calendari", Address.leading_from("/agenda").place
    assert_no_changes(-> { rows }) { write "/calendari\t/calendari", "/agenda\t/calendari" }
  end

  test "all of them ask for one purge, and nothing to write asks for none" do
    EdgePurge.delete_all
    write "/a\t/blog/calcotada", "/b\t/qui-som"
    assert_equal [EdgeTags::SITE], EdgePurge.pluck(:tag)

    EdgePurge.delete_all
    write "/a\t/blog/calcotada", "/b\t/qui-som"
    assert_empty EdgePurge.all
  end

  private

  def write(*lines)
    Tempfile.create do |file|
      file.write "# A comment\n", lines.join("\n")
      file.flush
      LegacyAddresses.new(Pathname(file.path)).tap { yield it if block_given? }.write
    end
  end

  def rows = Address.order(:id).pluck(:id, :path, :kind, :owner_id, :place, :updated_at)
end
