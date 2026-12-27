require "test_helper"
require "support/passkey_device"

# With real transactions, on two connections.
class PasskeyRaceTest < ActiveSupport::TestCase
  self.use_transactional_tests = false

  teardown { [Session, Passkey, PasskeyChallenge].each(&:delete_all) }

  test "of two equal answers that arrive at the same moment, one works" do
    device = PasskeyDevice.new
    request = Passkey.request_for(identities(:anna))
    Passkey.add identities(:anna).sessions.create!(opened_by: :email), device.make(request), request.challenge_token, user_agent: ""
    Passkey.update_all sign_count: 0

    5.times do
      request = Passkey.request
      answer = device.answer(request, sign_count: 0)

      assert_equal 1, at_once { Passkey.authenticate(answer, request.challenge_token) }.compact.size
    end
  end

  private

  def at_once
    barrier = Concurrent::CyclicBarrier.new(2)
    threads = Array.new(2) do
      Thread.new do
        Rails.application.executor.wrap do
          barrier.wait
          yield
        end
      end
    end
    threads.map(&:value)
  end
end
