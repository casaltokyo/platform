# Outside the server the forms load nothing of Cloudflare, and send STAND_IN.
class Fake::TurnstileGateway < TurnstileGateway
  include Fake::Recorder

  STAND_IN = "a person"

  private

  def check(answer, address)
    record :check, answer:, address: address
    answer == STAND_IN
  end
end
