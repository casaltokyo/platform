# A page as it would be with what is saved now, published or not. Never stored and never listed.
module ShowsDrafts
  extend ActiveSupport::Concern

  included do
    before_action -> { response.set_header "X-Robots-Tag", "noindex" }
  end

  def show
    @edition = @record.newest_edition(I18n.locale) || @record.newest_editions.first
    raise ActionController::RoutingError, "Not Found" unless @edition

    render "open/previews/show"
  end
end
