require "test_helper"
require "support/sample_corrections"

class CorrectionTest < ActiveSupport::TestCase
  include SampleCorrections

  setup do
    bring posts: [old_post("sopar", "Sopar de prova", paragraph("Dissabte 5 de maig, al Local de Prova. Porteu ganes, ganes i més ganes."), paragraph(words("mapa", link("https://example.com/mapa"))))]
    @post = of("sopar")
  end

  test "it changes words that are there once" do
    assert_predicate correction("5 de maig", "6 de maig"), :valid?
    {"9 de maig" => :missing, "ganes" => :repeated, "" => :blank}.each do |words, reason|
      assert correction(words, "altres").tap(&:valid?).errors.of_kind?(:old_words, reason), words
    end
    assert correction("5 de maig", "5 de maig").tap(&:valid?).errors.of_kind?(:new_words, :same)
    assert correction("5 de maig", " ").tap(&:valid?).errors.of_kind?(:new_words, :blank)
    assert correction("Sopar", "x" * 200, place: "title").tap(&:valid?).errors.of_kind?(:new_words, :too_long)
  end

  test "it leaves the format and the links as they are" do
    ["<a href=\"https://example.com/altre\">", "<p>"].each do |tag|
      assert correction("<a href=\"https://example.com/mapa\">", tag).tap(&:valid?).errors.of_kind?(:new_words, :not_only_words), tag
    end
    assert correction("example.com/mapa", "example.com/altre").tap(&:valid?).errors.of_kind?(:new_words, :not_only_words)
    assert correction("5 de maig", "<strong>6</strong> de maig").tap(&:valid?).errors.of_kind?(:new_words, :not_only_words)
    assert_predicate correction("mapa</a>", "plànol</a>"), :valid?
  end

  test "two paragraphs do not become one word" do
    assert_equal "ganes. mapa", correction("ganes.</p>\n<p><a>mapa", "x").then { it.in_words(it.old_words) }.squish
  end

  test "two of one title do not make it longer than a title can be" do
    correction("Sopar", "x" * 100, place: "title").save!

    assert correction("prova", "x" * 100, place: "title").tap(&:valid?).errors.of_kind?(:new_words, :too_long)
    assert_predicate correction("prova", "x" * 90, place: "title"), :valid?
  end

  test "two of them do not change the same words" do
    correction("5 de maig, al Local", "6 de maig, al Local").save!

    assert correction("al Local de Prova", "a la Sala de Prova").tap(&:valid?).errors.of_kind?(:new_words, :overlaps)
    assert_predicate correction("Porteu", "Porta"), :valid?
  end

  test "one of a Japanese text says what the words mean, and nothing that a member reads is in Japanese" do
    write_here(@post, "例の夕食", language: "ja", body: "<p>会場は例町です。</p>").publish(by: nil)
    japanese = correction("例町", "見本町", language: "ja")
    assert_not japanese.valid?
    assert_equal %i[old_meaning new_meaning], japanese.errors.attribute_names

    japanese.assign_attributes old_meaning: "Example Town", new_meaning: "Sample Town"
    assert_predicate japanese, :valid?
    japanese.assign_attributes reason: "It is not 例町", new_meaning: "見本町"
    assert_not japanese.valid?
    assert_equal %i[new_meaning reason], japanese.errors.attribute_names.sort
  end

  test "what somebody else decided or changed meanwhile is not decided again" do
    one = correction("5 de maig", "6 de maig").tap(&:save!)
    seen = one.mark
    assert one.reword(seen:, new_words: "7 de maig")

    assert_not one.refuse(seen:, by: members(:anna))
    assert one.refuse(seen: one.mark, by: members(:anna))
    assert_not one.reword(seen: one.mark, new_words: "8 de maig")
    assert_not one.keep(seen: one.mark)
    assert_equal ["refused", "7 de maig", members(:anna)], one.reload.values_at(:state, :new_words, :decided_by)

    assert one.take_back(seen: one.mark)
    assert_not one.take_back(seen: one.mark)
    assert_equal ["waiting", nil, nil], one.reload.values_at(:state, :decided_by, :decided_at)
  end

  test "one that was refused does not come back over another of the same words" do
    one = correction("5 de maig", "6 de maig").tap(&:save!)
    one.refuse seen: one.mark, by: members(:anna)
    correction("Dissabte 5", "Diumenge 5").save!

    assert_not one.take_back(seen: one.mark)
    assert_predicate one.reload, :refused?
  end

  test "after somebody publishes another text it still holds only if its words are there" do
    date, wish = correction("5 de maig", "6 de maig").tap(&:save!), correction("Porteu", "Porta").tap(&:save!)
    write_here(@post, "Sopar", body: "<p>Nou: 5 de maig</p>")
    assert_equal [false, false], [Correction.find(date.id).current?, Correction.find(date.id).fits_again?]

    @post.reload.draft_edition("ca").publish by: nil
    date, wish = Correction.find(date.id), Correction.find(wish.id)
    assert_equal [[false, true], [false, false]], [date, wish].map { [it.current?, it.fits_again?] }
    assert date.keep(seen: date.mark)
    assert_not wish.keep(seen: wish.mark)
    assert_predicate Correction.find(date.id), :current?
  end

  test "the list has first what changes a fact, in each record and among them" do
    bring posts: [old_post("a", "A", paragraph("un dos tres")), old_post("b", "B", paragraph("un dos tres"))]
    found of("a"), finding("un", "u")
    found of("b"), finding("un", "u"), finding("dos", "dues", kind: "price"), finding("tres", "3", kind: "name")

    assert_equal [["B", %w[name price language]], ["A", %w[language]]], Correction::List.new.groups.map { [it.title, it.corrections.map(&:kind)] }
  end

  test "a record in Japanese has the name that whoever read it gave in English" do
    bring posts: [old_post("cine", "映画の夕べ", paragraph("映画です"), language: "ja")]
    assert_nil of("cine").readable_name
    found of("cine"), finding("映画", "映像", language: "ja", old_meaning: "Film", new_meaning: "Video"), english_title: "Film evening"

    assert_equal ["Film evening"], Correction::List.new.groups.map(&:title)
  end

  test "deleting a record deletes its corrections and what was read of it" do
    found @post, finding("5 de maig", "6 de maig")
    @post.destroy!

    assert_equal [0, 0], [Correction.count, TextReading.count]
  end

  private

  def correction(old_words, new_words, language: "ca", place: "text_0_body")
    Correction.new(owner: Post.find(@post.id), language:, place:, old_words:, new_words:, kind: "date", reason: "The activity says so", reading: Post.find(@post.id).newest_edition(language).reading)
  end
end
