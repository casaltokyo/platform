class Public::BaseController < ApplicationController
  include EdgeCached
  include LanguageOfAddress

  helper_method :languages_here

  private

  # Those in which this address has a text of its own.
  def languages_here = I18n.available_locales
end
