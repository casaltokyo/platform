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
    assert_includes output, "Originals: 4\nOriginals copied: 4\n"
    assert_equal [true], [*ImportedRecord.all.map(&:record), *ArchivedFile.all].map(&:test_data).uniq
    assert_includes capture_io { import }.first, "Same: 4\n"
  end

  test "import tells how far it is while it runs" do
    Tempfile.create do |output|
      before, $stdout = $stdout, output
      import
      assert output.sync
    ensure
      $stdout = before
    end
  end

  test "on the server what comes is not marked as invented" do
    posts, events = Fake::WixGateway::POSTS, Fake::WixGateway::EVENTS
    stub_request(:get, %r{/v3/posts}).to_return body: {posts:, metaData: {total: posts.size}}.to_json
    stub_request(:post, %r{/events/query}).to_return body: {events:, pagingMetadata: {total: events.size}}.to_json
    stub_request(:post, %r{/files/query}).to_return body: {files: Fake::WixGateway.originals.map { |id, content| Fake::WixGateway.described(id, content) }, pagingMetadata: {cursors: {}}}.to_json
    stub_request(:get, %r{/folders}).to_return body: {folders: []}.to_json
    Fake::WixGateway.originals.each { |id, body| stub_request(:get, "https://static.wixstatic.com/media/#{id}").to_return body: }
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

  test "import takes a folder that arrives as a tar, and leaves nothing of it" do
    Dir.mktmpdir do |folder|
      Pathname(folder).join("addresses.tsv").write "/single-post/invented-3\t/blog/jocs\n"
      Dir.mktmpdir do |own|
        before, ENV["TMPDIR"] = ENV["TMPDIR"], own
        IO.popen(["tar", "--create", "--directory", folder, "."]) { |tar| from(tar) { capture_io { import "-" } } }
        assert_empty Dir.children(own)
      ensure
        ENV["TMPDIR"] = before
      end

      assert_equal "/blog/jocs", ImportedRecord.find_by!(outside_id: "invented-post-3").record.path
    end
  end

  test "what arrives and is no tar stops" do
    File.open(__FILE__) { |file| from(file) { capture_subprocess_io { assert_raises(ArgumentError) { import "-" } } } }
    assert_empty ImportedRecord.all
  end

  test "two imports do not run at once" do
    File.open("#{ApplicationRecord.connection_db_config.database}.importing", "w") do |other|
      other.flock File::LOCK_EX
      assert_equal "Another import is going on.\n", capture_io { assert_raises(SystemExit) { import } }.last
    end
    assert_empty ImportedRecord.all
  end

  test "import of a folder that does not exist stops" do
    assert_raises(ArgumentError) { import "no/such/folder" }
    assert_empty ImportedRecord.all
  end

  test "import that stops says why, and that nothing was written" do
    Fake::WixGateway.totals = {posts: 4}
    output = capture_io { assert_raises(SystemExit) { import } }

    assert_equal "No text was written. The old site has 4 posts and gave 3\n", output.last
    assert_empty ImportedRecord.all
  end

  test "the private import prints counts, and neither a name nor an address" do
    capture_io { import }
    2.times do
      output = capture_io { import nil, task: "old_site:import_private" }.join
      assert_includes output, "Contacts: 3\n"
      assert_includes output, "Yen of 2021: 7000\n"
      assert_no_match(/@|Invent|Carla|Oriol|Núria|Pol/, output)
    end
    assert_equal 4, Contact.where(test_data: true).count + PastSale.where(test_data: true).count
    assert_equal ["waiting"], Conversation.where(test_data: true).map(&:state)
  end

  test "the private import that stops says that nothing was written" do
    capture_io { import }
    Fake::WixGateway.totals = {payments: 9}
    output = capture_io { assert_raises(SystemExit) { import nil, task: "old_site:import_private" } }

    assert_equal "Nothing was written. The old site has 9 payments and gave 2\n", output.last
    assert_equal 0, Payment.count
  end

  test "the lessons that are owed come with counts alone" do
    files = {"lessons.tsv" => "email\tpack\tleft\tbought_on\texpires_on\tteacher\nelna@example.com\tPaquet de 10 classes particulars\t4\t#{1.month.ago.to_date}\t#{1.month.from_now.to_date}\troger@example.com\n",
             "lessons_totals.tsv" => "teacher\tpacks\tleft\nroger@example.com\t1\t4\n"}
    output = capture_io do
      Dir.mktmpdir do |folder|
        files.each { |name, content| Pathname(folder).join(name).write content }
        assert_raises(SystemExit) { import folder, task: "old_site:import_lessons" }
        contacts(:roger).identities.create! email_address: "roger@example.com"
        import folder, task: "old_site:import_lessons"
      end
    end

    assert_equal "No pack was written. lessons.tsv has something that cannot be used: teacher in line 2\n", output.last
    assert_equal "Packs new: 1\nLessons left: 4\n", output.first
  end

  test "the sheets of the board come with counts alone, and the readings are asked for apart" do
    files = {"calendar/2027.tsv" => "name\tdates\tkind\nReunió de prova\t3/2\tinternal\n", "expenses/totals.tsv" => "list\tlines\tcharged_to_grant\nform\t1\t\n",
             "expenses/form.tsv" => "when\tname\tactivity\tsupplier\tdescription\tissued_on\ttotal\tpayment_method\treimbursed\treceipt\n2/11/2026 9:00:00\tAnna\tFuncionament\tBotiga de prova\tGots\t1/11/2026\t500\tCasal\t\t-\n"}
    output = capture_io do
      Dir.mktmpdir do |folder|
        files.each { |name, content| Pathname(folder).join(name).tap { it.dirname.mkpath }.write content }
        %w[activities expenses].each { import folder, task: "old_site:import_#{it}" }
        Pathname(folder).join("expenses/form.tsv").write "when\n"
        assert_raises(SystemExit) { import folder, task: "old_site:import_expenses" }
      end
      Rake::Task["old_site:read_receipts"].execute
    end

    assert_includes output.first, "Activities new: 1\n"
    assert_includes output.first, "Expenses sent: 1\n"
    assert_includes output.first, "Receipts to read: 0\n"
    assert_match(/\ANo expense was written. form.tsv has no column name, /, output.last)
    assert_no_match(/Anna|Botiga|Reunió/, output.join)
  end

  private

  def from(input)
    before, $stdin = $stdin, input
    yield
  ensure
    $stdin = before
  end

  def import(folder = nil, task: "old_site:import") = Rake::Task[task].execute(Rake::TaskArguments.new([:folder], [folder]))
end
