# Sends the forms that are guarded against spam as a browser does, which says from which page they come.
module GuardedForms
  PERSON = Fake::TurnstileGateway::STAND_IN
  ORIGIN = "http://www.example.com"

  private

  def post_guarded(path, params, answer: PERSON, origin: ORIGIN, place: nil)
    post path, params: {**params, "cf-turnstile-response" => answer}.compact, headers: {"Origin" => origin, "X-Forwarded-For" => place}.compact
  end

  def subscribe(email_address, path: subscription_path, read: Consent.question(:newsletter, language: path.start_with?("/ja") ? "ja" : "ca").read, **)
    post_guarded(path, {read:, subscription_request: {email_address:}}, **)
  end

  def last_link
    mail = Fake::PostmarkGateway.sent.last[:mail]
    URI(mail.text_part.body.decoded[%r{https?://\S+}]).request_uri
  end
end
