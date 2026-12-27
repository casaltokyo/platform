# Sends the forms that are guarded against spam as a browser does, which says from which page they come.
module GuardedForms
  PERSON = Fake::TurnstileGateway::STAND_IN
  ORIGIN = "http://www.example.com"

  private

  def post_guarded(path, params, answer: PERSON, origin: ORIGIN, place: nil)
    post path, params: {**params, "cf-turnstile-response" => answer}.compact, headers: {"Origin" => origin, "X-Forwarded-For" => place}.compact
  end
end
