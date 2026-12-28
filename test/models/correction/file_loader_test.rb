require "test_helper"
require "support/sample_corrections"

class Correction::FileLoaderTest < ActiveSupport::TestCase
  include SampleCorrections

  setup do
    bring posts: %w[a b].map { old_post(it, it.upcase, paragraph("Un dinà i un sopà")) }
    @a, @b = of("a"), of("b")
  end

  test "each finding is checked against its text, and a text with one that does not match is not loaded" do
    loader = load_file findings_for(@a, finding("dinà", "dinar"), finding("berenà", "berenar")), findings_for(@b, finding("dinà", "dinar"))

    assert_equal ["Record 1, correction 2, old_words: aquestes paraules no surten al text"], loader.problems
    assert_equal({texts: 1, new: 1, here_already: 0, refused_before: 0}, loader.counts)
    assert_equal [@b], Correction.all.map(&:owner)
    assert_equal [@a], TextReading.unread.map(&:owner)
  end

  test "the same file again adds nothing, and what a member changed or refused stays" do
    file = findings_for(@a, finding("dinà", "dinar"), finding("sopà", "sopar"))
    load_file file
    changed, refused = @a.corrections.order(:id)
    changed.reword seen: changed.mark, new_words: "àpat"
    refused.refuse seen: refused.mark, by: members(:anna)
    loader = load_file(file)

    assert_equal [2, 0], loader.counts.values_at(:here_already, :new)
    assert_equal [["waiting", "àpat"], ["refused", "sopar"]], @a.corrections.order(:id).pluck(:state, :new_words)
  end

  test "a text that changed since it was written out is not marked as read" do
    file = findings_for(@a)
    write_here(@a, "Nou").publish(by: nil)

    assert_equal ["Record 1, the text in \"ca\" is another by now"], load_file(file).problems
    assert_equal [@a, @b], TextReading.unread.map(&:owner)
  end

  test "what is found in a newer text takes the place of what waited, and what was refused does not come back" do
    dinner, supper = found(@a, finding("dinà", "dinar"), finding("sopà", "sopar"))
    supper.refuse seen: supper.mark, by: members(:anna)
    write_here(@a, "Nou", body: "<p>Un dinà i un sopà nous</p>").publish(by: nil)
    loader = load_file(findings_for(@a.reload, finding("dinà", "àpat"), finding("sopà", "sopar")))

    assert_equal [1, 1], loader.counts.values_at(:new, :refused_before)
    assert_equal ["àpat"], @a.corrections.waiting.pluck(:new_words)
    assert_not Correction.exists?(dinner.id)
  end

  test "what is found in a draft of a member leaves what waits for the text under it" do
    one = found(@a, finding("dinà", "dinar")).sole
    draft = write_here(@a, "A mig escriure", body: "<p>Un berenà</p>")
    found @a.reload, finding("berenà", "berenar")
    @a.discard_draft "ca", seen: draft.mark

    assert_equal [one], Correction::List.new.groups.sole.corrections
  end

  test "what is found in the draft of an import takes the place of what waits for the text under it" do
    found @a, finding("dinà", "dinar")
    import posts: [old_post("a", "A", paragraph("Un dinà i un berenà")), old_post("b", "B", paragraph("Un dinà i un sopà"))]
    found @a.reload, finding("berenà", "berenar")

    assert_equal ["berenar"], @a.corrections.waiting.pluck(:new_words)
  end

  test "a record that was not brought, and one in Japanese without a name in English, are said" do
    japanese = posts(:only_japanese)
    assert_equal ["Record 1, there is no such record"], load_file(findings_for(japanese)).problems

    brought japanese, as: "x", language: "ja", text_digest: "x"
    [{}, {english_title: "映画"}].each { |title| assert_match(/english_title/, load_file(findings_for(japanese, **title)).problems.sole) }
    assert_empty load_file(findings_for(japanese, english_title: "Film evening")).problems
    assert_empty load_file(findings_for(japanese.reload)).problems
    assert_equal "Film evening", japanese.reload.readable_name
  end

  test "a file that is not of this form loads nothing" do
    good = findings_for(@a, finding("dinà", "dinar"))
    [findings_for(@b).merge("notes" => "x"), findings_for(@b, finding("dinà", "dinar").merge("nou" => "x")), findings_for(@b, finding("dinà", 1080)), findings_for(@b, finding("dinà", "dinar").except("text")), findings_for(@b, finding("dinà", "dinar", language: "ja")), "x"].each do |bad|
      assert_raises(ArgumentError) { load_file good, bad }
    end
    assert_equal [0, 0], [Correction.count, TextReading.count]
  end
end
