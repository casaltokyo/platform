require "test_helper"

class LocalesTest < ActiveSupport::TestCase
  # Catalan has a singular and Japanese does not, so a counted text is compared as one.
  PLURALS = %w[zero one two few many other]

  test "every text a visitor can see is in Catalan and in Japanese" do
    catalan, japanese = %w[ca ja].map { |locale| keys_of locale }

    assert_not_empty catalan
    assert_equal catalan, japanese
  end

  test "an error page speaks both languages" do
    pages = Rails.root.glob("public/*.html")

    assert_equal %w[400.html 404.html 422.html 500.html], pages.map { it.basename.to_s }.sort
    pages.each { |page| %w[ca ja].each { assert_includes page.read, "lang=\"#{it}\"", page.to_s } }
  end

  # The menu that the site begins with. The board can change its own, and these pages stay as they are.
  test "an error page links to every main page, in both languages" do
    links = FirstContent.texts["menu"].flat_map do |entry|
      path = entry["link"] || entry["entries"].first["link"]
      {"ca" => path, "ja" => "/ja#{path}".chomp("/")}.map { |locale, address| [address, entry[locale]] }
    end

    Rails.root.glob("public/*.html").each do |page|
      assert_equal links.sort, page.read.scan(/<li><a href="([^"]+)"[^>]*>([^<]+)/).sort, page.to_s
    end
  end

  test "an error page asks nobody for its look" do
    Rails.root.glob("public/*.html").each { assert_no_match(/<(?:link|script|img)|url\(|@import/, it.read, it.to_s) }
  end

  private

  # The board's workspace is in Catalan only.
  def keys_of(locale)
    files = Rails.root.glob("config/locales/*.#{locale}.yml")
    files.flat_map { flatten YAML.load_file(it).fetch(locale) }.reject { it.start_with? "gestio." }.uniq.sort
  end

  def flatten(texts, prefix = nil)
    return [prefix] if (texts.keys - PLURALS).empty?

    texts.flat_map do |key, value|
      path = [prefix, key].compact.join(".")
      value.is_a?(Hash) ? flatten(value, path) : path
    end
  end
end
