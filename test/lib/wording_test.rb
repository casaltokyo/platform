require "test_helper"
require "rake"

class WordingTest < ActiveSupport::TestCase
  setup do
    @folder = Pathname(Dir.mktmpdir)
    @locales = @folder.join("locales").tap(&:mkdir)
    english "{}"
    @folder.join("approved.yml").write "{}"
    say "visits", ca: {"visits" => {"title" => "Benvinguts, %{name}", "many" => {"one" => "Una", "other" => "Moltes"}}, "gestio" => {"visits" => "Visites"}}, ja: {"visits" => {"title" => "ようこそ"}}
  end

  teardown { @folder.rmtree }

  test "it has each sentence of visitors with its part, and none of the workspace" do
    assert_equal [["visits.many.one", "visits", "Una", nil], ["visits.many.other", "visits", "Moltes", nil], ["visits.title", "visits", "Benvinguts, %{name}", "ようこそ"]],
      wording.sentences.map { [it.key, it.part, it.catalan, it.japanese] }
  end

  test "a sentence is new until it is approved, and again when its Catalan, Japanese or English changes" do
    assert_equal 3, wording.waiting.size
    translate_all
    wording.approve wording.mark
    assert_empty wording.waiting

    say "visits", ja: {"visits" => {"title" => "いらっしゃいませ"}}
    assert_equal %w[visits.title], wording.waiting.map(&:key)
    assert_equal %w[visits.title], wording.without_english.map(&:key)
    translate_all
    assert_equal %w[visits.title], wording.waiting.map(&:key)
    wording.approve wording.mark

    english @folder.join("english.yml").read.sub("EN visits.title", "Another")
    assert_equal %w[visits.title], wording.waiting.map(&:key)
  end

  test "nothing is approved without its English, or with the mark of an older page" do
    assert_raises(Wording::Missing) { wording.approve wording.mark }
    translate_all
    good = @folder.join("english.yml").read
    english good.sub("EN visits.title", '" "')
    assert_raises(Wording::Missing) { wording.approve wording.mark }
    english good
    seen = wording.mark
    say "visits", ca: {"visits" => {"title" => "Hola"}}
    translate_all
    assert_raises(Wording::Changed) { wording.approve seen }
    assert_equal "{}", @folder.join("approved.yml").read
  end

  test "the place of a sentence that is gone goes too, and the English of the others stays" do
    translate_all
    say "visits", ca: {"visits" => {"title" => "Benvinguts, %{name}"}}
    wording.prepare_english
    assert_equal %w[visits.title], YAML.load_file(@folder.join("english.yml")).keys
    assert_equal "EN visits.title", wording.sentences.sole.english
  end

  test "the page shows the English, keeps the Japanese closed, marks what is new and lets nothing in as HTML" do
    say "visits", ca: {"visits" => {"title" => "<b>Hola</b>", "old" => "Vell"}}, ja: {"visits" => {"title" => "ようこそ"}}
    translate_all
    wording.approve wording.mark
    say "visits", ca: {"visits" => {"title" => "<b>Hola!</b>", "old" => "Vell"}}
    translate_all
    page = Nokogiri::HTML5(wording.page)

    changed, old = page.css("article.new"), page.css("article:not(.new)")
    assert_equal ["<b>Hola!</b>", "EN visits.title", "Changed"], ["[lang=ca]", ".english", ".mark"].map { changed.sole.at_css(it).text }
    assert_equal "ようこそ", changed.sole.at_css("details:not([open]) [lang=ja]").text
    assert_equal ["Vell", nil], [old.sole.at_css("[lang=ca]").text, old.sole.at_css(".mark")]
    assert_includes page.text, "wording:approve[#{wording.mark}]"
  end

  test "every sentence of the platform has its English, with the same gaps" do
    sentences = Wording.new.sentences
    gaps = ->(text) { text.to_s.scan(/%\{\w+\}/).uniq.sort }

    assert_operator sentences.size, :>, 800
    assert_empty Wording.new.without_english.map(&:key), "Run bin/rails wording:english and write what is missing"
    assert_empty sentences.reject { |sentence| gaps[sentence.english] == gaps["#{sentence.catalan} #{sentence.japanese}"] }.map(&:key)
  end

  private

  def wording = Wording.new(locales: @locales, folder: @folder)
  def english(text) = @folder.join("english.yml").write(text)

  def say(part, **texts)
    texts.each { |language, tree| @locales.join("#{part}.#{language}.yml").write({language.to_s => tree}.to_yaml) }
  end

  def translate_all
    wording.prepare_english
    entries = YAML.load_file(@folder.join("english.yml"))
    entries.each { |key, entry| entry["en"] ||= "EN #{key}" }
    english entries.to_yaml
  end
end
