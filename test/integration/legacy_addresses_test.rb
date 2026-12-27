require "test_helper"

class LegacyAddressesPagesTest < ActionDispatch::IntegrationTest
  setup { @list = LegacyAddresses.new }

  test "the list has one line for each address, in order, without a chain" do
    olds = LegacyAddresses::FILE.readlines(chomp: true).reject { it.start_with? "#" }.map { it.split("\t").first }

    assert_operator olds.size, :>, 300
    assert_equal olds.sort.uniq, olds
    assert_equal olds, @list.lines.keys
    assert_empty @list.lines.values.uniq.reject { @list.lines.fetch(it, it) == it }
    assert_empty @list.lines.values.grep(%r{\A/ja(/|\z)|\*})
  end

  test "the addresses on paper and those of the old site's lists are in it" do
    {"/nadal2026" => "/activitats/sopar-de-nadal-2026", "/rekishi" => "/rekishi", "/p" => "/patufets", "/patufetsprogramacio" => "/patufets/programacio", "/calendari" => "/activitats",
     "/blog-feed.xml" => "/blog", "/so/anything" => "/blog", "/pricing-plans/patufets-reserva-i-pagament" => "/patufets/reserva"}.each { |old, new| assert_equal new, @list.new_path(old), old }
  end

  test "every old address ends on a page, with one redirect at most" do
    # The fixtures give it another use.
    addresses(:poster).destroy!
    make_pages
    assert_empty @list.write

    @list.lines.each do |old, new|
      languages = old.start_with?("/ja/") ? [nil] : [nil, "/ja"]
      languages.each do |language|
        asked = "#{language}#{old.sub("*", "abc")}".then { (it == "/ja/") ? "/ja" : it }
        wanted = (language || old.start_with?("/ja/")) ? "/ja#{new unless new == "/"}" : new
        get URI::RFC2396_PARSER.escape(asked)
        unless asked == wanted
          assert_response :moved_permanently, asked
          assert_equal wanted, URI(response.location).path, asked
          get response.location
        end
        assert_response :success, asked
      end
    end
  end

  test "the address of an old post leads to that post" do
    posts(:calcotada).move_to "/blog/calcotada-2026"
    @list.write

    get "/single-post/cal%C3%A7otada-2026"
    assert_redirected_to "/blog/calcotada-2026"
    assert_response :moved_permanently
    follow_redirect!
    assert_select "h1", posts(:calcotada).live_edition("ca").title
  end

  private

  # One record for each new address that needs one, as the import will leave them.
  def make_pages
    @list.lines.values.uniq.reject { Address.without_record?(it) || Address.exists?(path: it) }.each do |path|
      record = case path
      when %r{\A/blog/} then Post.create!(published_at: 1.day.ago)
      when %r{\A/activitats/} then Activity.create!(kind_name: "free", phase: "details", starts_at: 1.month.ago, ends_at: 1.month.ago + 1.hour, announced_at: 2.months.ago)
      else Page.create!
      end
      assert record.move_to(path), "#{path}: #{record.errors.full_messages}"
      assert record.save_draft("ca", seen: nil, by: nil, title: "Prova", blocks: [{kind: "text", body: "<p>Hola</p>"}]).publish(by: nil), path
    end
  end
end
