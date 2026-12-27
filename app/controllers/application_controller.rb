class ApplicationController < ActionController::Base
  include RecordedAccess

  # Personal data is on most pages. A page that may be stored says so itself.
  before_action :no_store
  before_action -> { response.set_header "X-Robots-Tag", "noindex" }, if: :platform_host?

  helper_method :platform_host?

  stale_when_importmap_changes

  private

  def not_found = raise(ActionController::RoutingError, "Not Found")

  # The first address of APP_HOSTS is where the platform is tried and where the services call. Search
  # engines have to list the site only at the others, and can read there that they should not.
  def platform_host? = request.host == Rails.configuration.x.site_hosts.first
end
