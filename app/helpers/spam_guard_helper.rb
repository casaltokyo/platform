module SpamGuardHelper
  # A form for a controller that is SpamGuarded.
  def guarded_form_with(data: {}, **, &)
    form_with(**, data: {**data, controller: "turnstile", turnstile_key_value: turnstile_key, action: "focusin->turnstile#ask submit->turnstile#hold turbo:before-cache@document->turnstile#remove"}) do |form|
      safe_join [capture(form, &), render("open/shared/spam_guard")]
    end
  end

  def turnstile_stand_in = (Fake::TurnstileGateway::STAND_IN unless Rails.configuration.x.live_services)

  private

  def turnstile_key = (ServiceKeys.find(:turnstile_site_key) if Rails.configuration.x.live_services)
end
