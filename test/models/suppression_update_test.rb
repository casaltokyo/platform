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

  test "what is left in a trial is not told, because an import could not take it back there" do
    @merce.subscriptions.update_all test_data: true
    assert_no_difference(-> { SuppressionUpdate.count }) { @merce.reload.leave_newsletter because: :asked }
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

  test "whoever comes back while Postmark is told that they left can be written to again" do
    @merce.leave_newsletter because: :asked, subjects: %w[patufets]
    update = SuppressionUpdate.sole
    Fake::PostmarkGateway.meanwhile = -> { read @merce, "patufets" }
    update.carry_out

    assert_equal %i[suppress allow], told.map(&:first)
  end

  test "an address that is changed while Postmark is told that it can be written to is taken out" do
    SuppressionUpdate.ask @merce.identity, "activities"
    Fake::PostmarkGateway.meanwhile = -> { contacts(:merce).update! email_address: "merce@work.example.com" }
    SuppressionUpdate.order(:id).first.carry_out

    assert_equal [[:allow, "merce@example.com"], [:suppress, "merce@example.com"]], told.map { it.first(2) }
  end

  test "another main address can be written to, in the subjects of the person" do
    @merce.update! email_address: "merce@work.example.com"
    SuppressionUpdate.find_each(&:carry_out)

    assert_equal %w[newsletter-activities newsletter-patufets].map { [:allow, "merce@work.example.com", it] }, told.sort_by(&:last)
  end

  test "an address that is no longer the main one is taken out" do
    SuppressionUpdate.ask @merce.identity, "activities"
    @merce.update! email_address: "merce@work.example.com"
    SuppressionUpdate.order(:id).first.carry_out

    assert_equal [[:suppress, "merce@example.com", "newsletter-activities"]], told
  end

  test "a subject that comes from a contact that was joined can be written to again" do
    jordi = contacts(:jordi)
    read jordi, "general", "classes"
    jordi.leave_newsletter because: :asked, subjects: %w[classes]
    travel 1.day
    read @merce, "classes"
    SuppressionUpdate.destroy_all
    Contact::Merge.new(jordi, @merce).call
    SuppressionUpdate.find_each(&:carry_out)

    assert_includes told, [:allow, "jordi@example.com", "newsletter-classes"]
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
