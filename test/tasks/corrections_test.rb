require "test_helper"
require "rake"
require "support/sample_corrections"

class CorrectionsTaskTest < ActiveSupport::TestCase
  include SampleCorrections

  setup do
    Rails.application.load_tasks unless Rake::Task.task_defined?("corrections:texts")
    bring posts: [old_post("a", "Un nom de prova", paragraph("Un dinà"))]
  end

  test "the texts go out, the findings come in, and no word of them is printed or in the log" do
    log = StringIO.new
    output = Dir.mktmpdir do |folder|
      folder = Pathname(folder)
      text = with_log(log) { carry_out "texts", folder.join("texts") }
      record = YAML.safe_load_file(folder.join("texts/texts-001.yml")).sole
      findings = folder.join("findings.yml")
      findings.write [{**record.slice("record"), "read" => record["texts"].transform_values { it["reading"] }, "corrections" => [finding("dinà", "dinar secret")]}].to_yaml
      text + with_log(log) { carry_out "load", findings }
    end

    assert_equal "Files: 1\nTexts: 1\nBeing written: 0\nTexts: 1\nNew: 1\nHere already: 0\nRefused before: 0\n", output
    assert_equal "dinar secret", Correction.sole.new_words
    assert_includes log.string, "SELECT"
    ["Un nom de prova", "dinà", "dinar secret"].each { assert_not_includes log.string, it }
  end

  test "the task fails when something does not match, and says what without its words" do
    error = Dir.mktmpdir do |folder|
      findings = Pathname(folder).join("findings.yml").tap { it.write [findings_for(of("a"), finding("paraula secreta", "x"))].to_yaml }
      capture_io { assert_raises(SystemExit) { Rake::Task["corrections:load"].execute(path: findings.to_s) } }.last
    end

    assert_match(/Record 1, correction 1, old_words/, error)
    assert_not_includes error, "secreta"
  end

  private

  def carry_out(name, path) = capture_io { Rake::Task["corrections:#{name}"].execute({folder: path.to_s, path: path.to_s}) }.first

  def with_log(log)
    before, ActiveRecord::Base.logger = ActiveRecord::Base.logger, ActiveSupport::Logger.new(log)
    yield
  ensure
    ActiveRecord::Base.logger = before
  end
end
