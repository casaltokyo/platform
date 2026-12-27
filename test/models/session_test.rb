require "test_helper"

class SessionTest < ActiveSupport::TestCase
  setup { @session = identities(:anna).sessions.create!(opened_by: :email) }

  test "a session that is used stays open for 90 days" do
    3.times do
      travel 29.days
      assert_equal @session, Session.resume(@session.id)
    end

    travel 4.days
    assert_nil Session.resume(@session.id)
  end

  test "a session that is not used for 30 days is closed" do
    travel 30.days + 1.second

    assert_nil Session.resume(@session.id)
  end

  test "sessions that are over are deleted" do
    travel 31.days
    open = identities(:anna).sessions.create!(opened_by: :email)
    RetentionJob.perform_now

    assert_equal [open], Session.all
  end

  test "a session that is used every day is deleted after 90 days" do
    @session.update! created_at: 91.days.ago
    RetentionJob.perform_now

    assert_empty Session.all
  end

  test "only a session opened by email is fresh, and for 15 minutes" do
    assert_predicate @session, :fresh_from_email?
    assert_not_predicate identities(:anna).sessions.create!(opened_by: :passkey), :fresh_from_email?

    travel 15.minutes + 1.second
    assert_not_predicate @session, :fresh_from_email?
  end
end
