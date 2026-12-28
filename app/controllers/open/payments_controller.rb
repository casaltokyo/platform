# The page where somebody pays a booking, a pack of lessons or a donation, and what its script asks before each try. Its address has
# no secret, so the session says what is paid.
class Open::PaymentsController < Open::BaseController
  include SpamGuarded

  STRIPE = %w[https://js.stripe.com https://*.js.stripe.com]
  TURNSTILE = "https://challenges.cloudflare.com"

  before_action :find_payable
  guarded_against_spam only: :create
  rate_limit to: 15, within: 1.hour, only: :create, by: -> { @payable.id }, name: "paying", with: :too_many_tries
  # Whoever tries cards that are not theirs can begin as many donations as they like.
  rate_limit to: 30, within: 1.hour, only: :create, name: "donating", with: :too_many_tries, if: -> { @payable.is_a? Donation }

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

    show_payable unless @payable.ready_to_pay?
  end

  def create
    # Another window can have changed what the session pays.
    return try_again(t(".another_payment")) unless params[:payable] == @payable.id

    # Paid in another window. That it is late would send the person to begin again and pay twice.
    return render(json: {paid: true, done_url: payment_check_path}) if @payable.paid_already?

    payment = @payable.begin_payment(params[:way], seen: params[:seen]) or return try_again(@payable.errors.full_messages.first)

    render json: {client_secret: payment.start, return_url: door_url, done_url: door_url(redirect_status: "succeeded")}
    Incident.solve key: "stripe"
  rescue ApplicationGateway::Unavailable => error
    Rails.error.report error, handled: true
    try_again t(".unavailable")
  rescue ApplicationGateway::Refused => error
    Incident.leave error, key: "stripe", kind: "stripe"
    try_again t(".unavailable")
  end

  # Only the message of Stripe to the server says that it was paid, some seconds after the person has paid.
  def show
    @waiting = @payable.paying?
    redirect_to_link if !@waiting && opened_by_link?
  end

  # The way back has an address of its own, because the script of Stripe can read what the page to pay links to.
  def leave = show_payable

  private

  def find_payable
    @payable = Payable.named(session[:paying])
    redirect_to booking_path, status: :see_other if @payable.nil? || @payable.link_over?
  end

  # The address of the door reaches Stripe, so whoever came in through it does not get the link of the booking, which
  # can cancel it: they see how it is, and no more.
  def opened_by_link? = session[:paying_by_link] == @payable.key_to_pay
  helper_method :opened_by_link?

  def show_payable = opened_by_link? ? redirect_to_link : redirect_to(payment_check_path, status: :see_other)
  def redirect_to_link = redirect_to(public_send(:"#{@payable.model_name.singular}_path", secret: @payable.secret), status: :see_other)
  # Another payment can have begun in another window before this one ends, so the door says which one it was.
  def door_url(**) = payment_door_url(secret: @payable.generate_token_for(:paying), **)
  helper_method :door_url

  def right_host? = [nil, request.host].include?(StripeGateway.host)

  def try_again(problem) = render(json: {problem:}, status: :unprocessable_content)
  def too_many_tries = render(json: {problem: t("open.too_many_tries")}, status: :too_many_requests)
end
