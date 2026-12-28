require "test_helper"
require "support/everything_kept"
require "support/family_deleting"
require "support/inbound_mails"
require "support/patufets"
require "support/sample_conversations"
require "support/signing_up"

# What was deleted is nowhere, also in the tables that nobody thought of.
class NothingLeftBehindTest < ActionDispatch::IntegrationTest
  include EverythingKept
  include FamilyDeleting
  include InboundMails
  include Patufets
  include SampleConversations
  include SigningUp

  WORDS = ["Quimera", "quimera@example.com"]
  CONTENT = "%PDF Quimera"

  setup { LegalText.write_missing }

  test "a message with a file is deleted, and its words are in no table, file or job" do
    watching_files do
      write_and_answer
      everywhere = kept(*WORDS)
      %w[action_text_rich_texts.body contacts.email_address].each { assert_not_includes everywhere, it }
      %w[active_storage_blobs.filename conversations.email_address conversations.name conversations.subject files messages.body proposals.answer proposals.sent].each { assert_includes everywhere, it }
      assert_includes everywhere, "second copy"

      perform_enqueued_jobs { @conversation.destroy! }
      assert_empty kept(*WORDS)
    end
  end

  test "it is as gone three years after the last message as when somebody deletes it" do
    watching_files do
      write_and_answer
      travel Conversation::KEPT_FOR - 1.day
      perform_enqueued_jobs { RetentionJob.perform_now }
      assert_includes kept(*WORDS), "messages.body"
      travel 2.days
      perform_enqueued_jobs { RetentionJob.perform_now }
      assert_empty kept(*WORDS)
    end
  end

  test "an event that has not been worked on holds the mail, and one that failed for a month" do
    arrive only: ->(_) { false }, subject: "Quimera"
    assert_equal ["webhook_events.payload"], kept("Quimera")
    WebhookEvent.sole.update_columns state: "failed", updated_at: 29.days.ago
    RetentionJob.perform_now
    assert_equal ["webhook_events.payload"], kept("Quimera")
    WebhookEvent.sole.update_columns updated_at: 31.days.ago
    RetentionJob.perform_now
    assert_empty kept("Quimera")
  end

  test "of a family that deleted itself only what the page says stays, and of the children nothing" do
    two_weeks_before_the_session
    @pau.update! name: "Pol Quimera", allergies: "Quimeres"
    past = session_confirmed(@pau)
    past.update! name: "Quimera Prova", email_address: "quimera@example.com", phone: "090-0000-0000"
    merce = contacts(:merce)
    merce.update! name: "Quimera Prova"
    identities(:merce).update! email_address: "quimera@example.com"
    look_for_unfinished_work
    assert past.reload.money_came(way: "cash", received_at: Time.current, seen: past.total, by: members(:anna))
    look_for_unfinished_work
    travel_to @session.ends_at + 1.day
    Current.reset
    conversation "Sóc la Quimera", from: merce.reload
    merce.subscriptions.create! subject: "general", source: "site"
    merce.photo_refusals.create! name: "Quimera Prova", source: "message"
    SubscriptionRequest.create! email_address: "quimera@example.com", language: "ca", edition: editions(:about_ca), policy_edition: editions(:about_ca)
    contacts(:jordi).destroy!
    sign_in identities(:merce)
    get family_path
    assert_includes kept("Quimera", "Quimeres"), "attendees.name"

    open_deletion
    perform_enqueued_jobs { send_deletion account: "1" }
    assert_redirected_to sign_in_path
    assert_equal %w[payments.email_address payments.person photo_refusals.email_address photo_refusals.name subscriptions.left_address], kept(*WORDS)
    assert_empty kept("Pol Quimera", "Quimeres", "090-0000-0000", "Sóc la")
  end

  private

  def write_and_answer
    arrive from: "Quimera Prova <quimera@example.com>", subject: "La Quimera", text: "Sóc la Quimera", html: "<p>Sóc la Quimera</p>", files: [["quimera Quimera.pdf", "application/pdf", CONTENT]]
    @conversation = Conversation.find_by!(email_address: "quimera@example.com")
    proposal = @conversation.messages.sole.proposals.sole
    proposal.update! answer: proposal.answer.to_h.merge("summary" => "La Quimera pregunta")
    Current.reset
    assert @conversation.answer("Hola, Quimera", by: members(:anna), seen: @conversation.mark)
    perform_enqueued_jobs
    StoredFile.find_each(&:carry_out)
  end
end
