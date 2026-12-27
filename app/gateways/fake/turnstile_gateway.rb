# The forms send STAND_IN here, because they load nothing of Cloudflare without its keys.
class Fake::TurnstileGateway < TurnstileGateway
  include Fake::Recorder

  STAND_IN = "a person"

  private

  def check(answer, address)
    record :check, answer:, address: address
    answer == STAND_IN
  end
end
