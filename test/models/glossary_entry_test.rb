require "test_helper"

class GlossaryEntryTest < ActiveSupport::TestCase
  setup { GlossaryEntry.delete_all }

  test "a language that the glossary does not have raises" do
    [:ja, "jp"].each { |language| assert_raises(NoMatchingPatternError) { GlossaryEntry.in_text("castell", language:) } }
  end

  test "a word is found in the plural, behind an article and the other way round" do
    {
      "associació" => ["l'Associació", "L’ASSOCIACIÓ", "d'associacions"],
      "castell" => ["els castells.", "<b>castell</b>", "<b>ca</b>stell", "<li>castell</li><li>gralla</li>"],
      "castells" => ["un castell"],
      "colla castellera" => ["les colles castelleres"],
      "plaça" => ["les places"],
      "botiga" => ["botigues"],
      "biblioteca" => ["biblioteques"],
      "llengua" => ["les llengües"],
      "pluja" => ["pluges"],
      "família" => ["famílies", "la família".unicode_normalize(:nfd)],
      "curs" => ["els cursos"],
      "gos" => ["gossos"],
      "gust" => ["gustos"],
      "passeig" => ["passejos", "passeigs"],
      "desig" => ["desitjos"],
      "català" => ["catalans"],
      "francès" => ["francesos"],
      "país" => ["països"],
      "veí" => ["els veïns"],
      "ús" => ["els usos"],
      "lleig" => ["lletjos"],
      "vi" => ["vins"],
      "pa" => ["els pans"],
      "panellet" => ["panellets&nbsp;i castanyes"],
      "col·laboració" => ["col·laboracions"],
      "Sant Jordi" => ["la diada de Sant Jordi", "Sant&nbsp;Jordi", "si 3 < 4, Sant Jordi > res"],
      "l'Escola" => ["a l&#39;escola", "les escoles"],
      "la colla" => ["dues colles"]
    }.each do |word, texts|
      GlossaryEntry.delete_all
      add word
      texts.each { assert_equal [word], found(it), it }
    end
  end

  test "a word inside another one, in a tag or with something between is not found" do
    {"casal" => "un casalot", "os" => "cosos", "Sant Jordi" => "Sant Pere i Jordi", "pare" => "comparem", "strong" => "<strong>hola</strong>", "mà" => "ma"}.each do |word, text|
      GlossaryEntry.delete_all
      add word
      assert_empty found(text), word
    end
  end

  test "a Japanese text is searched for the Japanese" do
    add "castell", "人間の塔"
    add "gralla", "グラリャ"

    assert_equal ["castell"], found("<p>今年も人間の塔を見ます。gralla</p>", language: "ja")
    assert_equal ["castell"], found("<p>人間<b>の</b>塔</p>", language: "ja")
  end

  test "a word is there once, whatever its capitals" do
    add "Casal"
    entry = GlossaryEntry.new(catalan: " CASAL ", japanese: "カザル")

    assert_not_predicate entry, :valid?
    assert_equal ["Paraula en català ja és al glossari"], entry.errors.full_messages
    assert GlossaryEntry.sole.update(japanese: "カザル")
  end

  test "a search does without accents and capitals, and looks in all three" do
    add "associació", "協会", "El Casal n'és una"
    add "castell", "人間の塔"

    {"ASSOCIACIO" => %w[associació], "協" => %w[associació], "casal" => %w[associació], "塔" => %w[castell], "castell " => %w[castell], "" => %w[associació castell], "z" => []}.each do |query, words|
      assert_equal words, GlossaryEntry.search(query).map(&:catalan), query
    end
  end

  test "the order is that of the alphabet" do
    %w[xocolata àvia Zona avi].each { add it }

    assert_equal %w[avi àvia xocolata Zona], GlossaryEntry.in_order.map(&:catalan)
  end

  test "the file adds what is missing, and keeps what a member wrote" do
    add "castell", "カステイ"
    path = file "- {catalan: Castell, japanese: 人間の塔}\n- {catalan: gralla, japanese: グラリャ, note: Un instrument}\n"

    assert_equal [1, 0], Array.new(2) { GlossaryEntry.load_file path }
    assert_equal [%w[castell カステイ], %w[gralla グラリャ]], GlossaryEntry.in_order.map { [it.catalan, it.japanese] }
  end

  test "a file with a mistake adds nothing" do
    assert_raises(ActiveRecord::RecordInvalid) { GlossaryEntry.load_file file("- {catalan: gralla, japanese: グラリャ}\n- {catalan: castell}\n") }
    assert_empty GlossaryEntry.all
  end

  private

  def add(catalan, japanese = "訳", note = nil) = GlossaryEntry.create!(catalan:, japanese:, note:)
  def found(text, language: "ca") = GlossaryEntry.in_text(text, language:).map(&:catalan)

  def file(content)
    @file = Tempfile.create("glossary").tap { it.write(content) && it.flush }
    @file.path
  end

  def teardown = @file && File.delete(@file.path)
end
