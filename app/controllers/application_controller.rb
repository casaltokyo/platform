class ApplicationController < ActionController::Base
  # Personal data is on most pages. A page that may be stored says so itself.
  before_action :no_store

  helper_method :publicly_cached?

  stale_when_importmap_changes

  private

  def publicly_cached? = false
end
