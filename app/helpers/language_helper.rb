module LanguageHelper
  # The address of a page, given in Catalan, in another language.
  def address_in(locale, path)
    return path if locale == I18n.default_locale

    "/#{locale}#{path unless path == "/"}"
  end

  # The page that is open, in another language.
  def this_page_in(locale) = address_in(locale, catalan_path)

  private

  def catalan_path = request.path.sub(%r{\A/(?:#{(I18n.available_locales - [I18n.default_locale]).join "|"})(?=/|\z)}, "").presence || "/"
end
