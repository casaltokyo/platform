# For a form that anybody can send. It has to come from a page of ours, from a person, and not many times in a
# minute. The form is guarded_form_with, and the controller defines try_again, which shows it with what was
# typed and the reason.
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

  # When nobody can tell, nothing is accepted. The board hears of what will not mend itself.
  def sent_by_person?
    TurnstileGateway.current(part: nil).person?(params["cf-turnstile-response"], address: request.remote_ip).tap { Incident.solve key: "turnstile" }
  rescue ApplicationGateway::Unavailable => error
    Rails.error.report error, handled: true
    false
  rescue ApplicationGateway::Refused => error
    Incident.leave error, key: "turnstile", kind: "turnstile"
    false
  end
end
