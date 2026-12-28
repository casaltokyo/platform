require "test_helper"
require "support/at_once"

# With real transactions, on two connections.
class StopRaceTest < ActionDispatch::IntegrationTest
  include AtOnce

  # Both have to see that the pack can be stopped before either of them stops it.
  module SlowLook
    def can_be_stopped? = super.tap { sleep 0.1 if Thread.current[:slow_look] }
  end
  LessonPack.prepend SlowLook

  self.use_transactional_tests = false

  teardown { [LessonPack::Message, Refund, Payment, Lesson, Session, EdgePurge].each(&:delete_all) }

  test "of two members who stop a pack at the same moment one gives the money back, and the other is told" do
    pack = lesson_packs(:offered)
    pack.update_columns state: "paid", paid_at: Time.current
    payment = pack.payments.create!(amount: pack.price, accepts: %w[card], way: "card", stripe_id: "pi_race", status: "succeeded", state: "done", received_at: Time.current)
    pack.lessons.create! given_on: pack.offered_on, marked_by: members(:anna)
    seen = pack.reload.mark_to_stop
    browsers = %i[anna bernat].map { |name| open_session.tap { it.sign_in members(name) } }

    at_once do |number|
      Thread.current[:slow_look] = true
      browsers[number].post gestio_lesson_pack_stop_path(pack), params: {seen:, stop: {because: "pupil", number: "3", note: "Fins aviat."}}
    end

    browsers.each { assert_equal gestio_lesson_pack_url(pack), it.response.location }
    assert_equal [1, 1], [browsers.count { it.flash[:notice] }, browsers.count { it.flash[:alert] }]
    assert_equal [[payment, 12_000]], Refund.all.map { [it.payment, it.amount] }
    assert_equal 1, pack.messages.stopped.count
    assert_equal "stopped", pack.reload.state
  end
end
