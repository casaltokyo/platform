require "test_helper"
require "rake"

class OldSiteTaskTest < ActiveSupport::TestCase
  setup do
    ImportedRecord.delete_all
    Rails.application.load_tasks unless Rake::Task.task_defined?("old_site:import")
  end

  test "import brings the invented site, marked as invented, and prints counts and no title" do
    output = capture_io { import }.first

    assert_includes output, "Posts: 3\nEvents: 1\n"
    assert_includes output, "New: 4\n"
    Fake::WixGateway::POSTS.pluck("title").each { assert_not_includes output, it }
    assert_equal [true], ImportedRecord.all.map { it.record.test_data }.uniq
    assert_includes capture_io { import }.first, "Same: 4\n"
  end

  test "on the server what comes is not marked as invented" do
    posts, events = Fake::WixGateway::POSTS, Fake::WixGateway::EVENTS
    stub_request(:get, %r{/v3/posts}).to_return body: {posts:, metaData: {total: posts.size}}.to_json
    stub_request(:post, %r{/events/query}).to_return body: {events:, pagingMetadata: {total: events.size}}.to_json
    on_the_server(wix_api_key: "key", wix_site_id: "site") { capture_io { import } }

    assert_equal [false], [*ImportedRecord.all, *ImportedRecord.all.map(&:record)].map(&:test_data).uniq
  end

  test "import takes the folder, and an address from there is in no line that it prints" do
    Dir.mktmpdir do |folder|
      Pathname(folder).join("addresses.tsv").write "/single-post/en-prova\t/blog/en-prova\n/single-post/invented-3\t/blog/jocs\n"
      output = capture_io { import folder }.first

      assert_equal "/blog/jocs", ImportedRecord.find_by!(outside_id: "invented-post-3").record.path
      assert_match(/Addresses waiting: \d+/, output)
      assert_not_includes output, "en-prova"
    end
  end

  test "import of a folder that does not exist stops" do
    assert_raises(ArgumentError) { import "no/such/folder" }
    assert_empty ImportedRecord.all
  end

  test "import that stops says why, and that nothing was written" do
    Fake::WixGateway.totals = {posts: 4}
    output = capture_io { assert_raises(SystemExit) { import } }

    assert_equal "Nothing was written. The old site has 4 posts and gave 3\n", output.last
    assert_empty ImportedRecord.all
  end

  private

  def import(folder = nil) = Rake::Task["old_site:import"].execute(Rake::TaskArguments.new([:folder], [folder]))
end
