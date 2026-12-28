require "test_helper"

class SubscriptionTest < ActiveSupport::TestCase
  setup do
    @merce = contacts(:merce)
    @read = Consent.question(:newsletter, language: "ca")
  end

  test "each subject keeps where it came from, since when, and the text that was read" do
    freeze_time
    subscribe %w[general patufets]

    row = @merce.subscriptions.find_by!(subject: "patufets")
    assert_equal ["site", Time.current, editions(:newsletter_ca), editions(:privacy_ca)], [row.source, row.created_at, row.consent.edition, row.consent.policy_edition]
    assert_equal %w[general patufets], @merce.subjects.sort
  end

  test "subscribing again adds nothing" do
    2.times { subscribe %w[general] }

    assert_equal [1, 1], [@merce.subscriptions.count, @merce.consents.count]
  end

  test "leaving one subject keeps the others, and coming back is a new row" do
    subscribe %w[general activities]
    @merce.leave_newsletter because: :asked, subjects: %w[activities]
    assert_equal %w[general], @merce.subjects

    subscribe %w[activities]
    assert_equal %w[activities general], @merce.subjects.sort
    assert_equal ["asked", nil], @merce.subscriptions.where(subject: "activities").order(:created_at).pluck(:left_because)
  end

  test "somebody who chooses leaves the rest, also when the text has changed since" do
    subscribe %w[general activities]

    assert_not @merce.choose_subjects(%w[general classes], shown: %w[general activities], read: "another text")
    assert_equal %w[general], @merce.subjects

    assert @merce.choose_subjects(%w[classes], shown: %w[general], read: Consent.question(:newsletter).read)
    assert_equal %w[classes], @merce.subjects
    assert_equal "preferences", @merce.subscriptions.current.sole.source
  end

  test "only what changed on the page of the subjects counts" do
    subscribe %w[general patufets]
    assert @merce.choose_subjects(%w[general], shown: %w[general], read: nil)
    assert_equal %w[general patufets], @merce.subjects.sort

    @merce.leave_newsletter because: :asked
    assert @merce.choose_subjects(%w[general classes], shown: %w[general], read: @read.read)
    assert_equal %w[classes], @merce.subjects
  end

  test "a contact without any address receives nothing" do
    subscribe %w[general]
    @merce.update! email_address: ""
    assert_equal %w[general], @merce.subjects, "another address takes its place"

    @merce.update! email_address: ""
    assert_empty @merce.subjects
    assert_equal %w[no_address], @merce.subscriptions.map(&:left_because)
  end

  test "that somebody received it is known for three years from the last issue that they got" do
    subscribe %w[general]
    sent = Time.current
    issue = newsletter_issues(:autumn)
    batch = issue.batches.create!(subject: "general", state: "done", left_at: sent, due_at: sent)
    issue.deliveries.create! batch:, contact: @merce, edition: issue.editions.first, state: "sent"
    travel_to 2.years.from_now
    @merce.leave_newsletter because: :asked
    row = @merce.subscriptions.sole
    assert_equal sent.to_i, row.last_sent_at.to_i

    travel_to sent + 3.years - 1.day
    assert_equal [0, true], [Subscription.forget_old, Subscription.exists?(row.id)]
    travel 2.days
    assert_equal [1, false], [Subscription.forget_old, Subscription.exists?(row.id)]
  end

  test "leaving needs no published text" do
    subscribe %w[general activities]
    editions(:newsletter_ca, :newsletter_ja).each { it.update_columns state: "archived" }

    assert_not @merce.choose_subjects(%w[general classes], shown: %w[general activities], read: @read.read)
    assert @merce.choose_subjects([], shown: %w[general], read: nil)
    assert_empty @merce.subjects
  end

  test "of two contacts that are joined, the last decision about each subject counts" do
    jordi = contacts(:jordi)
    subscribe %w[general activities patufets]
    travel 1.day
    subscribe %w[general activities classes], jordi
    jordi.leave_newsletter because: :complaint, subjects: %w[general]
    jordi.leave_newsletter because: :dead_address, subjects: %w[activities]
    Contact::Merge.new(@merce, jordi).call

    assert_equal %w[activities classes patufets], @merce.reload.subjects.sort
    assert_equal %w[complaint complaint], @merce.subscriptions.where(subject: "general").pluck(:left_because)
  end

  test "of two contacts that are joined, what one of them or the board stopped stays stopped since then" do
    jordi = contacts(:jordi)
    subscribe %w[general activities]
    travel 1.day
    freeze_time
    subscribe %w[general activities], jordi
    jordi.leave_newsletter because: :asked, subjects: %w[general]
    jordi.leave_newsletter because: :board, subjects: %w[activities]
    left = Time.current
    travel 1.day
    Contact::Merge.new(@merce, jordi).call

    assert_empty @merce.reload.subjects
    assert_equal [left] * 4, @merce.subscriptions.pluck(:left_at)
  end

  test "whoever left before the other one asked for it keeps getting it" do
    subscribe %w[general], contacts(:jordi)
    contacts(:jordi).leave_newsletter because: :asked
    travel 1.day
    subscribe %w[general]
    Contact::Merge.new(@merce, contacts(:jordi)).call

    assert_equal %w[general], @merce.reload.subjects
  end

  test "a contact that is deleted leaves that it asked for the newsletter, with the text and the address, for three years" do
    subscribe %w[general]
    other = @merce.consents.create!(form: "sign_up", **Consent.question(:data_abroad).to_consent)
    @merce.reload.destroy!

    kept = Subscription.sole
    assert_equal [nil, "deleted", "merce@example.com"], kept.values_at(:contact_id, :left_because, :left_address)
    assert_equal [kept.consent, nil], Consent.sole.then { [it, it.contact_id] }
    assert_not Consent.exists?(other.id)

    travel_to 3.years.from_now - 1.day
    assert_equal 0, Subscription.forget_old
    travel 2.days
    assert_equal 1, Subscription.forget_old
    assert_equal [0, 0], [Subscription.count, Consent.count]
  end

  test "requests are forgotten after their link has ended" do
    old, new = [8.days.ago, 6.days.ago].map { |time| request(created_at: time) }
    RetentionJob.perform_now

    assert_equal [false, true], [old, new].map { SubscriptionRequest.exists?(it.id) }
  end

  test "every subject has a name in both languages" do
    I18n.available_locales.each do |locale|
      assert_equal 4, Subscription::SUBJECTS.map { I18n.t!(it, scope: "newsletter.subjects", locale:) }.uniq.size
    end
  end

  private

  def subscribe(subjects, contact = @merce) = contact.subscribe(subjects, source: :site, **@read.to_consent)
  def request(**) = SubscriptionRequest.create!(email_address: "nova@example.com", language: "ca", edition: @read.edition, policy_edition: @read.policy, **)
end
