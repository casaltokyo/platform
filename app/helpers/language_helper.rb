module LanguageHelper
  # The address of a page, given in Catalan, in another language.
  def address_in(locale, path) = Address.in_language(locale, path)

  # The parameter of an address in this language.
  def locale_of(language) = (language unless language.to_s == I18n.default_locale.to_s)

  def page_of(record) = address_in(I18n.locale, record.path)

  # The Catalan address of a page, given in any language.
  def catalan(path) = Address.catalan(path)

  # The page that is open, in another language. What follows the question mark stays, because a page
  # that a personal link opens is lost without its secret.
  def this_page_in(locale) = [address_in(locale, catalan_path), request.query_string.presence].compact.join("?")

  def open_page_at?(path) = catalan_path == path

  # For words beside a form that is half filled in, which a link would otherwise leave.
  def in_new_tab(html) = html.gsub("<a ", '<a target="_blank" ').html_safe

  private

  def catalan_path = catalan(request.path)
end
