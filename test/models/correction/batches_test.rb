require "test_helper"
require "support/sample_corrections"

class Correction::BatchesTest < ActiveSupport::TestCase
  include SampleCorrections

  test "a text goes out with both languages and what its record says" do
    bring events: [old_event("sopar", "Sopar", paragraph("Un dinà"), location: {name: "Sala de Prova", address: {formattedAddress: "Example 1-2-3"}})]
    activity = of("sopar")
    write_here(activity, "例の夕食", language: "ja").publish(by: nil)
    activity.rates.create! category: "adult", price: 5000
    record = write["texts-001.yml"].sole

    assert_equal ["Activity/#{activity.id}", activity.path], record.values_at("record", "address")
    assert_equal ["2021-12-04 18:00, Saturday", "2021-12-04 21:00, Saturday", false], record["facts"].values_at("starts", "ends", "cancelled")
    assert_equal ["Sala de Prova", "Example 1-2-3"], record["facts"]["venue"].values_at("name_ca", "address")
    assert_equal [{"category" => "adult", "price" => 5000}], record["facts"]["prices"]
    assert_equal({"reading" => activity.reload.live_edition("ca").reading, "unread" => true, "words" => {"title" => "Sopar", "text_0_body" => "<p>Un dinà</p>"}}, record["texts"]["ca"])
    assert_equal "例の夕食", record["texts"]["ja"]["words"]["title"]
  end

  test "what was read stays out, and comes back when it changes, with the other language next to it" do
    bring posts: [old_post("a", "A"), old_post("b", "B")]
    write_here(of("a"), "例", language: "ja").publish(by: nil)
    found of("a")
    assert_equal ["Post/#{of("b").id}"], write["texts-001.yml"].pluck("record")

    write_here(of("a"), "A nova").publish(by: nil)
    found of("b")
    assert_equal({"ca" => true, "ja" => false}, write["texts-001.yml"].sole["texts"].transform_values { it["unread"] })
  end

  test "a post goes out with its day and its author, and one that was deleted does not" do
    bring posts: [old_post("a", "A"), old_post("b", "B")]
    of("a").update! author: "Anna Prova"
    of("b").destroy
    record = write["texts-001.yml"].sole

    assert_equal ["Post/#{of("a").id}", "Anna Prova"], [record["record"], record["facts"]["author"]]
    assert_match(/\A\d{4}-\d\d-\d\d \d\d:\d\d, \w+day\z/, record["facts"]["published"])
  end

  test "what a member is writing waits, and what was written here is not read" do
    bring posts: [old_post("a", "A"), old_post("b", "B")]
    write_here of("a"), "A mig escriure"
    files = write

    assert_equal ["Post/#{of("b").id}"], files["texts-001.yml"].pluck("record")
    assert_equal({files: 1, texts: 1, being_written: 1}, @counts)
  end

  test "each file has ten records, and only its owner can open it" do
    bring posts: 11.times.map { old_post("post-#{it}", "Prova #{it}") }
    files = write { |folder| assert_equal [0o600], folder.children.map { it.stat.mode & 0o777 }.uniq }

    assert_equal [10, 1], files.except("glossary.yml").values.map(&:size)
    assert_includes files["glossary.yml"].pluck("japanese"), GlossaryEntry.first.japanese
  end

  test "the folder is outside the repository and empty" do
    assert_match(/outside/, assert_raises(ArgumentError) { Correction::Batches.new(Rails.root.join("tmp/texts")) }.message)
    Dir.mktmpdir do |folder|
      Pathname(folder).join("old.yml").write "x"
      assert_match(/empty/, assert_raises(ArgumentError) { Correction::Batches.new(folder) }.message)
    end
  end

  private

  def write
    Dir.mktmpdir do |folder|
      @counts = Correction::Batches.new(folder).tap(&:write).counts
      yield Pathname(folder) if block_given?
      Pathname(folder).children.sort.to_h { [it.basename.to_s, YAML.safe_load_file(it)] }
    end
  end
end
