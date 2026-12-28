# For a form that anybody can send. It has to come from a page of ours, from a person, and not many times in a
# minute. The view uses guarded_form_with, and the controller defines asked: the record with what was typed, for
# the form that is shown again.
module SpamGuarded
  extend ActiveSupport::Concern

  MOST_IN_A_MINUTE = 20

  class_methods do
    def guarded_against_spam(only:)
      rate_limit to: MOST_IN_A_MINUTE, within: 1.minute, only:, with: :too_many_tries
      before_action(only:) { try_again t("open.spam_guard.refused") unless request.origin == request.base_url && sent_by_person? }
    end
  end

  private

  def try_again(reason = nil)
    asked
    flash.now[:alert] = reason
    render :new, status: :unprocessable_content
  end

  # Turbo shows the answer to a form only when it redirects or is an error.
  def unavailable = render(:unavailable, status: request.post? ? :unprocessable_content : :ok)

  def too_many_tries = redirect_to(url_for(action: :new), status: :see_other, alert: t("open.too_many_tries"))

  def sent_by_person?
    TurnstileGateway.current(part: nil).person?(params["cf-turnstile-response"], address: request.remote_ip).tap { |accepted| Incident.solve key: "turnstile" if accepted }
  rescue ApplicationGateway::Unavailable => error
    Rails.error.report error, handled: true
    false
  rescue ApplicationGateway::Refused => error
    Incident.leave error, key: "turnstile", kind: "turnstile"
    false
  end
end
