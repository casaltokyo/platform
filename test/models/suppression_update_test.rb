require "test_helper"
require "support/newsletter_readers"

class SuppressionUpdateTest < ActiveSupport::TestCase
  include NewsletterReaders

  setup do
    @merce = contacts(:merce)
    read @merce, "activities", "patufets"
    SuppressionUpdate.destroy_all
  end

  test "leaving a subject leaves it at Postmark too, and only that one" do
    perform_enqueued_jobs { @merce.leave_newsletter because: :asked, subjects: %w[patufets] }

    assert_equal %w[activities], @merce.subjects
    assert_equal [[:suppress, "merce@example.com", "newsletter-patufets"]], told
  end

  test "a complaint stops the four of them at Postmark" do
    read @merce, "general", "classes"
    SuppressionUpdate.destroy_all
    perform_enqueued_jobs { @merce.leave_newsletter because: :complaint }

    assert_equal Subscription::SUBJECTS.map { "newsletter-#{it}" }.sort, told.map(&:last).sort
    assert_equal [:suppress], told.map(&:first).uniq
  end

  test "whoever comes back can be written to again" do
    @merce.leave_newsletter because: :asked, subjects: %w[patufets]
    read @merce, "patufets"
    SuppressionUpdate.find_each(&:carry_out)

    assert_equal [:allow], told.map(&:first).uniq
  end

  test "another main address can be written to, in the subjects of the person" do
    @merce.update! email_address: "merce@work.example.com"
    SuppressionUpdate.find_each(&:carry_out)

    assert_equal %w[newsletter-activities newsletter-patufets].map { [:allow, "merce@work.example.com", it] }, told.sort_by(&:last)
  end

  test "whoever has no address any more has nothing to tell" do
    contacts(:jordi).then do |jordi|
      read jordi, "general"
      SuppressionUpdate.destroy_all
      jordi.update! name: "Jordi Prova", email_address: ""
      assert_empty jordi.subjects
    end
    assert_empty SuppressionUpdate.all
  end

  test "without a key at Postmark there is nobody to tell" do
    on_the_server { @merce.leave_newsletter because: :asked }
    assert_empty SuppressionUpdate.all
  end

  private

  def told = Fake::PostmarkGateway.sent.map { it.values_at(:call, :address, :stream) }
end
