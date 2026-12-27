# Catalan at /, Japanese at /ja. Only the address decides, never the browser or a cookie: stored
# pages are the same for everybody.
module LanguageOfAddress
  extend ActiveSupport::Concern

  included { around_action :speak_language_of_address }

  private

  # Links stay in the language of the page.
  def default_url_options = {**super, locale: (I18n.locale unless I18n.locale == I18n.default_locale)}

  def speak_language_of_address(&) = I18n.with_locale(request.path_parameters[:locale] || I18n.default_locale, &)
end
