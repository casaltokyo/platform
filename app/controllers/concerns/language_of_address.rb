# Catalan at /, Japanese at /ja. Only the address decides, never the browser or a cookie: stored
# pages are the same for everybody.
module LanguageOfAddress
  extend ActiveSupport::Concern

  # Links lead to the language that is spoken. A mail has no address, and is in the language of the
  # page that asked for it. The workspace has no language: give its addresses locale: nil.
  module InLinks
    def default_url_options = super.merge(locale: (I18n.locale unless I18n.locale == I18n.default_locale))
  end
  include InLinks

  included { around_action :speak_language_of_address }

  private

  def speak_language_of_address(&) = I18n.with_locale(request.path_parameters[:locale] || I18n.default_locale, &)
end
