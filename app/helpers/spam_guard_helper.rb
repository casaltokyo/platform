module SpamGuardHelper
  # What data asks of another controller when the form is sent comes after the check.
  def guarded_form_with(data: {}, **, &)
    controller = token_list("turnstile", data[:controller])
    action = token_list("focusin->turnstile#ask submit->turnstile#hold turbo:before-cache@document->turnstile#remove", data[:action])
    form_with(**, data: {**data, controller:, action:, turnstile_key_value: turnstile_key}) do |form|
      safe_join [capture(form, &), render("open/shared/spam_guard")]
    end
  end

  def turnstile_stand_in = (Fake::TurnstileGateway::STAND_IN unless Rails.configuration.x.live_services)

  private

  def turnstile_key = (ServiceKeys.find(:turnstile_site_key) if Rails.configuration.x.live_services)
end
