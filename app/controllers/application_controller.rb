class ApplicationController < ActionController::Base
  # Personal data is on most pages. A page that may be stored says so itself.
  before_action :no_store

  stale_when_importmap_changes
end
