require "test_helper"

class LocalesTest < ActiveSupport::TestCase
  # Catalan has a singular and Japanese does not, so a counted text is compared as one.
  PLURALS = %w[zero one two few many other]

  test "every text a visitor can see is in Catalan and in Japanese" do
    catalan, japanese = %w[ca ja].map { |locale| keys_of locale }

    assert_not_empty catalan
    assert_equal catalan, japanese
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
