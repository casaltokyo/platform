require "test_helper"
require "support/newsletter_readers"

class NewsletterIssue::SendingTest < ActiveSupport::TestCase
  include NewsletterReaders

  setup do
    @anna, @issue, @merce, @jordi = members(:anna), newsletter_issues(:autumn), contacts(:merce), contacts(:jordi)
    read @merce, "activities"
  end

  test "it goes to whoever receives its subject, once, each in their language" do
    read @jordi, "activities", "general"
    reader "nuria", "activities", language: "ja"
    reader "pere", "patufets"
    assert_empty @issue.obstacles
    assert send_out
    carry_out

    subjects = {"merce@example.com" => "Butlletí de tardor", "jordi@example.com" => "Butlletí de tardor / 秋のニュースレター", "nuria@example.com" => "秋のニュースレター"}
    assert_equal subjects, mails.to_h { [it.destinations.sole, it.subject] }
    assert_equal %w[newsletter-activities], mails.map(&:message_stream).uniq
    assert_equal contacts(:merce).identity, reader_of(mails.find { it.destinations == ["merce@example.com"] })
    assert_equal ["sent"], @issue.deliveries.map(&:state).uniq
    assert_equal Fake::PostmarkGateway.sent.pluck(:message_id).sort, @issue.deliveries.map(&:message_id).sort
  end

  test "whoever left, or was never on the list, gets nothing" do
    reader("pere", "activities").leave_newsletter because: :asked
    reader "nuria"
    assert send_out
    carry_out

    assert_equal %w[merce@example.com], written_to
  end

  test "the first issue goes to whoever receives anything, once, and one press ends it all" do
    read @merce, "general", "patufets"
    read @jordi, "patufets"
    @issue = welcome
    assert send_out
    carry_out

    assert_equal %w[jordi@example.com merce@example.com], written_to
    header = mails.find { it.destinations == ["merce@example.com"] }["List-Unsubscribe"].value
    assert_equal "newsletter-general", mails.first.message_stream
    assert_no_match(/subject=/, header)
  end

  test "the first issue leaves in the stream of a subject that each one still receives" do
    read @jordi, "general", "classes"
    @jordi.leave_newsletter because: :asked, subjects: %w[general]
    read @merce, "general"
    @issue = welcome
    assert send_out
    carry_out

    assert_equal({"merce@example.com" => "newsletter-general", "jordi@example.com" => "newsletter-classes"}, mails.to_h { [it.destinations.sole, it.message_stream] })
  end

  test "whoever is on the way is not sent to again, and whoever was passed over can be" do
    assert send_out
    assert_empty again.still_to_get
    assert_equal [:nobody], again.obstacles

    @merce.leave_newsletter because: :asked
    carry_out
    read @merce, "activities"
    assert_equal [@merce], again.still_to_get
  end

  test "an issue that only the board got can be deleted" do
    assert send_out
    carry_out
    assert again.destroy
  end

  test "it cannot be sent without the text in both languages, approved" do
    @issue.live_edition("ja").update_columns state: "archived"
    assert_equal [:no_text_ja], again.obstacles
    assert_not send_out(again)
    assert_empty @issue.deliveries

    write_draft "ca"
    assert_equal %i[not_approved_ca no_text_ja], again.obstacles
  end

  test "it cannot be sent with a translation that is behind, or an activity that is over" do
    editions(:autumn_ja).update_columns source_version: 0
    assert_equal [:outdated_ja], again.obstacles

    editions(:autumn_ja).update_columns source_version: 1
    activities(:chestnuts).update_columns cancelled_at: Time.current
    assert_equal %i[not_valid_ca not_valid_ja], again.obstacles
  end

  test "it cannot be sent while the part is off, without the address of the association, or to nobody" do
    parts(:newsletter).switch_off
    registered_addresses(:association).destroy!
    @merce.leave_newsletter because: :asked
    assert_equal %i[part_off no_address nobody], again.obstacles
  end

  test "it is not sent when it is no longer what the member saw" do
    seen = @issue.sending_mark
    read @jordi, "activities"
    assert_not @issue.send_out(by: @anna, seen:)
    seen = again.sending_mark
    write_draft("ca").publish(by: @anna)
    @issue.confirm_translation "ja", seen: again.newest_edition("ja").mark, source: again.newest_edition("ca").reading
    assert_empty again.obstacles
    assert_not again.send_out(by: @anna, seen:)
    NewsletterIssue.create! purpose: "welcome", sent_at: 1.day.ago
    seen = again.sending_mark
    assert_not for_everybody { again.send_out(by: @anna, seen:) }
    assert_empty @issue.deliveries
  end

  test "before mail leaves for everybody only the allowed get it, and the others get it later" do
    reader "pere", "activities", at: "example.org"
    assert_equal [2, 1], [@issue.still_to_get.size, @issue.reached_now.size]
    assert send_out
    carry_out
    assert_equal %w[merce@example.com], written_to
    assert_not again.sent?
    assert_equal [:nobody], again.obstacles

    welcome.update! sent_at: Time.current
    for_everybody do
      @issue = again
      assert send_out
      carry_out
    end
    assert_equal %w[merce@example.com pere@example.org], written_to
    assert_equal @anna, again.sent_by
  end

  test "once it was sent to everybody it is not sent again, changed or deleted" do
    welcome.update! sent_at: Time.current
    for_everybody do
      assert send_out
      reader "pere", "activities"
      assert_equal [:already_sent], again.obstacles
      assert_not send_out(again)
    end
    assert_not again.publishable?
    assert_not again.destroy
    assert_not again.update(subject: "general")
    assert_match "ja s'ha enviat", again.why_needed
  end

  test "the first issue goes before any other" do
    welcome
    for_everybody { assert_equal [:welcome_first], again.obstacles }
    welcome.update! sent_at: Time.current
    for_everybody { assert_empty again.obstacles }
  end

  test "the readers go in batches that Postmark takes" do
    (PostmarkGateway::LARGEST_BATCH + 1).times { reader "p#{it}", "activities" }
    assert send_out
    assert_equal [2, 100], @issue.batches.map { it.deliveries.count }.sort
  end

  test "somebody who is deleted from the contacts leaves the count as it was" do
    send_out
    carry_out
    @merce.destroy!
    assert_equal ["sent", nil], @issue.deliveries.sole.then { [it.state, it.contact] }
  end

  test "somebody who is deleted from the contacts does not hide those who still have to get it" do
    send_out
    carry_out
    @merce.destroy!
    read @jordi, "activities"
    assert_equal [@jordi], again.still_to_get
  end

  test "it does not go to others than the member saw, when somebody changes for whom it is" do
    read @jordi, "classes"
    seen = @issue.sending_mark
    again.update! subject: "classes"
    assert_equal 1, again.reached_now.size
    assert_not again.send_out(by: @anna, seen:)
  end

  private

  def again = NewsletterIssue.find(@issue.id)

  def write_draft(language) = again.save_draft(language, seen: again.newest_edition(language).mark, by: @anna, title: "Un altre", blocks: [{kind: "text", body: "<p>Hola</p>"}])

  def welcome
    NewsletterIssue.write_welcome
    NewsletterIssue.welcome.sole.tap { |issue| issue.newest_editions.each { it.publish(by: @anna) } }.then { NewsletterIssue.find(it.id) }
  end
end
