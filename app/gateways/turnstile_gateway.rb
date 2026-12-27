# Tells a person from a program, normally without asking anything. A form calls it while the visitor waits,
# so it gives up soon.
class TurnstileGateway < ApplicationGateway
  ADDRESS = URI("https://challenges.cloudflare.com/turnstile/v0/siteverify")
  # The longest that Cloudflare gives.
  LONGEST_ANSWER = 2048
  OUR_FAULT = %w[missing-input-secret invalid-input-secret bad-request]

  self.keys = %i[turnstile_secret_key turnstile_site_key]
  self.longest_silence = 5

  def person?(answer, address:)
    return false if answer.blank? || answer.length > LONGEST_ANSWER

    check answer, address
  end

  private

  # An answer is good once.
  def check(answer, address)
    request = Net::HTTP::Post.new(ADDRESS)
    request.set_form_data secret: ServiceKeys[:turnstile_secret_key], response: answer, remoteip: address
    result = JSON.parse(exchange(request).body)
    codes = result.fetch("error-codes", [])
    raise Refused, "Turnstile: #{codes.join ", "}" if codes.intersect? OUR_FAULT
    raise Unavailable, "Turnstile: internal-error" if codes.include? "internal-error"

    result.fetch("success")
  end
end
