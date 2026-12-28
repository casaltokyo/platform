# The page where somebody pays, and what its script asks before each try. Its address has no secret, so the session
# says what is paid. Each kind of payable has a controller of its own, which finds it, begins its payment and says
# where its door is, and a door that inherits from Open::PaymentDoorsController.
class Open::PayingController < Open::BaseController
  include SpamGuarded

  STRIPE = %w[https://js.stripe.com https://*.js.stripe.com]
  TURNSTILE = "https://challenges.cloudflare.com"

  before_action :find_payable
  guarded_against_spam only: :create
  rate_limit to: 15, within: 1.hour, only: :create, by: -> { @payable.id }, name: "paying", with: :too_many_tries

  before_action(only: :new) do
    request.content_security_policy_nonce_generator = ->(_) { SecureRandom.base64(16) }
    request.content_security_policy_nonce_directives = %w[script-src]
  end
  content_security_policy only: :new do |policy|
    policy.default_src :self
    policy.base_uri :none
    policy.connect_src :self, "https://api.stripe.com"
    policy.form_action :self
    policy.frame_ancestors :none
    policy.frame_src(*STRIPE, "https://hooks.stripe.com", TURNSTILE)
    policy.img_src :self, :data
    policy.object_src :none
    policy.script_src :self, *STRIPE, TURNSTILE
    # The fields of Stripe place themselves with it.
    policy.style_src :self, :unsafe_inline
  end

  def new
    return redirect_to(door_url(host: StripeGateway.host), status: :see_other, allow_other_host: true) unless right_host?

    leave unless @payable.ready_to_pay?
  end

  def create
    # Another window can have changed what the session pays.
    return try_again(t(".another")) unless params[:payable] == @payable.id

    # Paid in another window. That it is late would send the person to begin and pay again.
    return render(json: {paid: true, done_url: path_to_wait}) if paid_already?

    payment = begin_payment or return try_again(@payable.errors.full_messages.first)

    render json: {client_secret: payment.start, return_url: door_url, done_url:}
    Incident.solve key: "stripe"
  rescue ApplicationGateway::Unavailable => error
    Rails.error.report error, handled: true
    try_again t("open.payments.create.unavailable")
  rescue ApplicationGateway::Refused => error
    Incident.leave error, key: "stripe", kind: "stripe"
    try_again t("open.payments.create.unavailable")
  end

  private

  # Where the script goes once Stripe has taken the money.
  def done_url = path_to_wait

  def token = @payable.generate_token_for(:paying)
  def right_host? = [nil, request.host].include?(StripeGateway.host)

  def try_again(problem) = render(json: {problem:}, status: :unprocessable_content)
  def too_many_tries = render(json: {problem: t("open.too_many_tries")}, status: :too_many_requests)
end
