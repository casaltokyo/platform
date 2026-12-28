require "test_helper"
require "support/newsletter_readers"

class NewsletterIssue::BatchTest < ActiveSupport::TestCase
  include NewsletterReaders

  setup do
    @issue, @merce, @jordi = newsletter_issues(:autumn), contacts(:merce), contacts(:jordi)
    [@merce, @jordi].each { read it, "activities" }
    assert send_out
    @batch = @issue.batches.sole
  end

  test "a server that stops before the request sends it on the next try" do
    @batch.claim
    travel 11.minutes
    @batch.reload.carry_out

    assert_equal [2, "done"], [mails.size, @batch.reload.state]
  end

  test "a server that stops after the request does not send it twice, and asks Postmark" do
    stop_after_the_request
    travel 11.minutes
    @batch.reload.carry_out

    assert_equal [2, "done", %w[sent sent]], [mails.size, @batch.reload.state, states]
    assert @issue.deliveries.all?(&:message_id)
  end

  test "an answer that was lost is looked up, and nobody gets it twice" do
    Fake::PostmarkGateway.loses_answers = true
    @batch.carry_out
    assert_equal ["pending", %w[waiting waiting]], [@batch.reload.state, states]

    try_again
    assert_equal [2, "done", %w[sent sent]], [mails.size, @batch.reload.state, states]
  end

  test "an answer about fewer mails than were sent counts as lost" do
    Fake::PostmarkGateway.omits_an_answer = true
    @batch.carry_out
    assert_equal ["pending", %w[waiting waiting]], [@batch.reload.state, states]

    try_again
    assert_equal [2, "done", %w[sent sent]], [mails.size, @batch.reload.state, states]
  end

  test "what Postmark never tells is for the board, and is not sent again" do
    @batch.claim
    @batch.update_columns left_at: Time.current, state: "pending", attempts: 0
    5.times { try_again }

    assert_equal ["failed", 0, 2], [@batch.reload.state, mails.size, @issue.deliveries.unclear.count]
    assert_empty NewsletterIssue.find(@issue.id).still_to_get
    assert_match "No se sap si han arribat 2 correus", Incident.unsolved.sole.reason

    @batch.try_again
    @batch.reload.carry_out
    assert_empty mails
  end

  test "an answer that is lost in the last try is still looked up" do
    @batch.update! attempts: 4
    Fake::PostmarkGateway.loses_answers = true
    @batch.carry_out
    assert_equal "pending", @batch.reload.state

    try_again
    assert_equal [2, "done"], [mails.size, @batch.reload.state]
  end

  test "it is looked up where it left, also when the issue is for others by now" do
    Fake::PostmarkGateway.loses_answers = true
    @batch.carry_out
    @issue.update! subject: "classes"

    try_again
    assert_equal ["done", %w[sent sent]], [@batch.reload.state, states]
  end

  test "somebody whom mail no longer reaches does not stop the others" do
    @jordi.update! email_address: "jordi@example.org"
    @batch.carry_out
    assert_equal ["done", %w[merce@example.com]], [@batch.reload.state, written_to]
    assert_equal [@jordi], NewsletterIssue.find(@issue.id).still_to_get
  end

  test "mail that is turned off in the middle of a sending stops it, and nobody loses it" do
    @issue.update! sent_at: Time.current, sent_by: members(:anna)
    @batch.carry_out
    assert_equal ["failed", %w[waiting waiting]], [@batch.reload.state, states]
    assert_match "han deixat de sortir", Incident.unsolved.sole.reason

    @batch.try_again
    for_everybody { @batch.reload.carry_out }
    assert_equal ["done", 2], [@batch.reload.state, mails.size]
  end

  test "when Postmark refuses one address the others get it" do
    Fake::PostmarkGateway.refusals["jordi@example.com"] = 406
    @batch.carry_out

    assert_equal %w[merce@example.com], written_to
    assert_equal [["refused", 406]], @jordi.newsletter_deliveries.pluck(:state, :refusal)
    assert_equal ["done", "sent"], [@batch.reload.state, @merce.newsletter_deliveries.sole.state]
    assert_empty Incident.all
  end

  test "a fault of our account stops nobody for good" do
    Fake::PostmarkGateway.refusals["jordi@example.com"] = 412
    @batch.carry_out
    assert_equal ["failed", %w[sent waiting]], [@batch.reload.state, states]
    assert_equal "Postmark: 412", Incident.unsolved.sole.reason
    assert_empty @issue.deliveries.unclear

    Fake::PostmarkGateway.refusals.clear
    @batch.try_again
    @batch.reload.carry_out
    assert_equal %w[jordi@example.com merce@example.com], written_to
  end

  test "a request that never arrived is made again" do
    Fake::PostmarkGateway.fail_with ApplicationGateway::Unavailable.new("Postmark: 429")
    @batch.carry_out
    Fake::PostmarkGateway.fail_with nil
    assert_nil @batch.reload.left_at
    try_again

    assert_equal [2, "done"], [mails.size, @batch.reload.state]
  end

  test "whoever leaves or is deleted before it goes out gets nothing" do
    @merce.leave_newsletter because: :asked
    @jordi.destroy!
    @batch.carry_out

    assert_empty mails
    assert_equal ["done", %w[skipped skipped]], [@batch.reload.state, states]
  end

  test "whoever leaves while the mails are made gets nothing" do
    made = []
    while_the_mails_are_made { made << @merce.leave_newsletter(because: :asked) }

    assert_equal [2, %w[jordi@example.com]], [made.size, written_to]
  end

  test "whoever changes their address while the mails are made gets it at the new one, with their own links" do
    while_the_mails_are_made { @merce.update! email_address: "prova@example.com" }

    assert_equal %w[jordi@example.com prova@example.com], written_to
    assert_equal %w[jordi@example.com prova@example.com], mails.map { reader_of(it).email_address }.sort
  end

  test "mail that is turned off while the mails are made stops the batch, and nobody loses it" do
    @issue.update! sent_at: Time.current, sent_by: members(:anna)
    for_everybody do
      while_the_mails_are_made { PostmarkGateway.define_singleton_method(:reaches_everybody?) { false } }
    end

    assert_equal ["failed", nil, %w[waiting waiting]], [@batch.reload.state, @batch.left_at, states]
    assert_empty mails
  end

  test "its mails leave the subject that they were sent for, also when the issue is for others by now" do
    @issue.update! subject: "classes"
    @batch.reload.carry_out

    assert_equal [["newsletter-activities", true]], mails.map { [it.message_stream, it["List-Unsubscribe"].value.include?("subject=activities")] }.uniq
    mails.each { |mail| [mail.text_part, mail.html_part].each { assert_includes it.decoded, "Activitats" } }
  end

  test "two contacts that became one get it once" do
    Contact::Merge.new(@jordi, @merce).call
    @batch.carry_out
    assert_equal %w[sent skipped], states
    assert_equal 1, mails.size
  end

  test "whoever got it already does not get it as the other contact that they were" do
    first, last = @issue.deliveries.order(:id).to_a
    last.update! state: "sent"
    Contact::Merge.new(last.contact, first.contact).call
    @batch.carry_out
    assert_empty mails
    assert_equal %w[sent skipped], states
  end

  test "nothing leaves once the part is off, until it is on again" do
    parts(:newsletter).switch_off
    @batch.carry_out
    assert_equal ["failed", nil, %w[waiting waiting]], [@batch.reload.state, @batch.left_at, states]
    assert_empty mails

    parts(:newsletter).switch_on
    @batch.try_again
    @batch.reload.carry_out
    assert_equal 2, mails.size
  end

  private

  def states = @issue.deliveries.reload.map(&:state).sort

  def while_the_mails_are_made(&change)
    ActiveSupport::Notifications.subscribed(->(*) { change.call }, "process.action_mailer") { @batch.carry_out }
  end

  def try_again
    travel 20.minutes
    @batch.reload.carry_out
  end

  # The process is gone, so nothing of what follows the request runs.
  def stop_after_the_request
    @batch.define_singleton_method(:keep) { |_| throw :stopped }
    catch(:stopped) { @batch.carry_out }
    assert_equal 2, mails.size
  end
end
