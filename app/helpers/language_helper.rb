module LanguageHelper
  # The address of a page, given in Catalan, in another language.
  def address_in(locale, path)
    return path if locale == I18n.default_locale

    "/#{locale}#{path unless path == "/"}"
  end

  # The Catalan address of a page, given in any language.
  def catalan(path) = path.sub(%r{\A/(?:#{(I18n.available_locales - [I18n.default_locale]).join "|"})(?=/|\z)}, "").presence || "/"

  # The page that is open, in another language. What follows the question mark stays, because a page
  # that a personal link opens is lost without its secret.
  def this_page_in(locale) = [address_in(locale, catalan_path), request.query_string.presence].compact.join("?")

  def open_page_at?(path) = catalan_path == path

  private

  # The home page also answers at /ja.html.
  def catalan_path = catalan(request.path.delete_suffix(".html"))
end
