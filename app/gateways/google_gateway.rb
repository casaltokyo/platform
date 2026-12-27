# Signs in to Google as the service account. Each Google service adds its scope and its calls.
class GoogleGateway < ApplicationGateway
  TOKEN_URI = URI("https://oauth2.googleapis.com/token")
  # Google accepts it for an hour.
  TOKEN_KEPT_FOR = 50.minutes
  RATE_LIMITS = %w[rateLimitExceeded userRateLimitExceeded]

  self.keys = %i[google_service_account]
  class_attribute :scope

  private

  def exchange_as_account(request)
    request["Authorization"] = "Bearer #{token}"
    exchange request
  end

  def json_request(uri, body, method: Net::HTTP::Post)
    method.new(uri, "Content-Type" => "application/json; charset=UTF-8").tap { it.body = body.to_json }
  end

  def token
    return @token if @token_renewed_at&.after? TOKEN_KEPT_FOR.ago

    request = Net::HTTP::Post.new(TOKEN_URI)
    request.set_form_data grant_type: "urn:ietf:params:oauth:grant-type:jwt-bearer", assertion: assertion
    @token = JSON.parse(exchange(request).body).fetch("access_token")
    @token_renewed_at = Time.current
    @token
  end

  def assertion
    account = JSON.parse(ServiceKeys[:google_service_account])
    now = Time.current.to_i
    claims = {iss: account.fetch("client_email"), scope:, aud: TOKEN_URI.to_s, iat: now, exp: now + 1.hour.to_i}
    unsigned = [{alg: "RS256", typ: "JWT"}, claims].map { encode it.to_json }.join(".")
    "#{unsigned}.#{encode OpenSSL::PKey::RSA.new(account.fetch("private_key")).sign("SHA256", unsigned)}"
  end

  def encode(text) = Base64.urlsafe_encode64(text, padding: false)

  # Google answers some of its rate limits with 403.
  def temporary?(response) = super || (response.code == "403" && error_in(response)[:errors].to_a.any? { it[:reason].in? RATE_LIMITS })

  def explain(response)
    error = error_in(response)
    error[:errors].to_a.first&.dig(:reason) || error[:status] || error[:description]
  end

  # The token address answers {"error": "invalid_grant", "error_description": "..."} instead.
  def error_in(response)
    case JSON.parse(response.body, symbolize_names: true)
    in {error: Hash => error} then error
    in {error_description: description} then {description:}
    else {}
    end
  rescue JSON::ParserError
    {}
  end
end
