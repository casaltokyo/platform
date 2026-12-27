# Pages and files that Cloudflare stores: the same for everybody, without a session, and with the tags of
# what they show. An error or a piece of a page is not stored.
module EdgeCached
  extend ActiveSupport::Concern

  # Cloudflare ignores the rest, and a purge of an ignored tag would not find the page.
  # It has no smaller limit for this header: only all headers together may not pass 128 KB.
  MOST_TAGS = 1000

  included do
    class_attribute :browsers_keep_for, default: 0.seconds
    # A purge can get lost, and then this ends the old copy.
    class_attribute :edge_keeps_for, default: 1.day
    # Carried by every answer of the controller.
    class_attribute :tag_of_all, default: EdgeTags::SITE

    after_action :store_at_edge, if: :storable?
  end

  private

  # Here and not in a callback, because another callback could come before it.
  def process_action(*)
    let_only_the_address_decide_the_format
    close_session_and_cookies
    EdgeTags.start tag_of_all
    super
  end

  # A script can ask for another one in a header, which is not in the key of the copy, and would get the
  # page without its layout.
  def let_only_the_address_decide_the_format = request.set_header("HTTP_ACCEPT", Mime[:html].to_s)

  # Reading finds nothing, and writing is an error. Without a session Rails also leaves out the token
  # of a form, which in a stored page would be one visitor's token for everybody.
  # The cookies of the request are hidden, because one can also say who is signed in.
  def close_session_and_cookies
    request.session = ActionDispatch::Request::Session.disabled(request)
    request.delete_header "HTTP_COOKIE"
    request.cookie_jar = ActionDispatch::Cookies::CookieJar.build(request, {})
  end

  # A frame arrives without the layout, and Cloudflare would give it to whoever opens the address.
  # The body of a GET also changes the parameters, and is not in the key of the copy.
  def storable?
    response.status.in?(NoStoreByDefault::STORABLE) && !turbo_frame_request? && request.request_parameters.empty? && EdgeTags.shown.size <= MOST_TAGS
  end

  def store_at_edge
    expires_in browsers_keep_for, public: true, "s-maxage": edge_keeps_for.to_i
    response.headers["cache-tag"] = EdgeTags.shown.map { CloudflareGateway.name_of it }.join(",")
  end
end
