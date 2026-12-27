# Receives the messages of an outside service. A subclass is named after the service and defines
# authentic?, with one of the checks below, and outside_id, the service's number of the event.
class Hooks::BaseController < ApplicationController
  STRIPE_TOLERANCE = 5.minutes

  skip_forgery_protection
  before_action { head :unauthorized unless authentic? }

  def create
    WebhookEvent.receive source: controller_name, outside_id:, payload: request.raw_post.force_encoding("UTF-8")
    head :ok
  end

  # Read from what is signed. The address and the content type are not: with another number there, an
  # old message would count as new.
  def params = @_params ||= ActionController::Parameters.new(JSON.parse(request.raw_post))

  private

  # The log would otherwise keep whole messages.
  def process_action(*)
    request.set_header "action_dispatch.parameter_filter", [/./]
    super
  end

  def password?(key)
    authenticate_with_http_basic { |_, password| same? password, ServiceKeys.find(key) }
  end

  def stripe_signature?(key)
    fields = request.headers["Stripe-Signature"].to_s.split(",").map { it.split("=", 2) }.group_by(&:first).transform_values { it.map(&:last) }
    time = fields["t"].to_a.first.to_s
    secret = ServiceKeys.find(key) or return false
    return false if (Time.current.to_i - time.to_i).abs > STRIPE_TOLERANCE

    expected = OpenSSL::HMAC.hexdigest("SHA256", secret, "#{time}.#{request.raw_post}")
    fields["v1"].to_a.any? { same? it, expected }
  end

  def discord_signature?(key)
    public_key = ServiceKeys.find(key) or return false

    signature = [request.headers["X-Signature-Ed25519"].to_s].pack("H*")
    signed = "#{request.headers["X-Signature-Timestamp"]}#{request.raw_post}"
    OpenSSL::PKey.new_raw_public_key("ED25519", [public_key].pack("H*")).verify(nil, signature, signed)
  end

  def same?(given, expected) = expected.present? && ActiveSupport::SecurityUtils.secure_compare(given.to_s, expected)
end
