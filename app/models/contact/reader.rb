# What a contact receives of the newsletter.
module Contact::Reader
  extend ActiveSupport::Concern

  included do
    has_many :subscriptions, dependent: :destroy
    # Postmark may have stopped writing to the new address when it was of somebody who left.
    after_update :allow_at_postmark, if: :saved_change_to_identity_id?
  end

  def allow_at_postmark = subjects.each { SuppressionUpdate.ask identity, it }

  def subjects = subscriptions.current.pluck(:subject).uniq

  def subscribe(subjects, source:, **consented)
    with_lock do
      added = subjects - self.subjects
      next if added.empty?

      consent = consents.create!(form: "newsletter", **consented)
      mark = trying?
      added.each { subscriptions.create! subject: it, source:, consent:, test_data: mark }
    end
  end

  def leave_newsletter(because:, subjects: Subscription::SUBJECTS, **)
    with_lock { subscriptions.current.where(subject: subjects).find_each { |subscription| subscription.leave(because, **) } }
  end

  # `shown` are those that the person had when the page was opened: what was ticked then and still is asks for
  # nothing, because they can have left since. False when the new ones were not added, because the text is not
  # the one that was read. Those that are no longer chosen are left all the same.
  def choose_subjects(chosen, shown:, read:)
    leave_newsletter because: :asked, subjects: shown - chosen
    added = chosen - shown
    return true if (added - subjects).empty?
    return false unless Consent.published?(:newsletter)

    question = Consent.question(:newsletter)
    return false unless question.read == read

    subscribe added, source: :preferences, **question.to_consent
    true
  end

  # After two contacts became one: if either of them left a subject, it counts from then on.
  # `addresses` says where each subscription was read before.
  def keep_last_word(addresses)
    subscriptions.current.find_each do |subscription|
      last = subscriptions.where(subject: subscription.subject, left_because: Subscription::DECISIONS, left_at: subscription.created_at..).order(:left_at).last
      subscription.leave last.left_because, at: last.left_at, address: addresses[subscription.id] if last
    end
  end
end
