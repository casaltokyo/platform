# What a contact receives of the newsletter.
module Contact::Reader
  extend ActiveSupport::Concern

  included { has_many :subscriptions, dependent: :destroy }

  def subjects = subscriptions.current.pluck(:subject).uniq

  def subscribe(subjects, source:, **read)
    with_lock do
      added = subjects - self.subjects
      next if added.empty?

      consent = consents.create!(form: "newsletter", **read)
      added.each { subscriptions.create! subject: it, source:, consent: }
    end
  end

  def leave_newsletter(because:, subjects: Subscription::SUBJECTS)
    with_lock { subscriptions.current.where(subject: subjects).find_each { it.leave because } }
  end

  # Leaves the subjects that are not chosen, whatever happens with the others: false when those could not be
  # added, because the text beside the button is not the one that was read.
  def choose_subjects(chosen, read:)
    leave_newsletter because: :asked, subjects: Subscription::SUBJECTS - chosen
    return true if (chosen - subjects).empty?
    return false unless Consent.published?(:newsletter)

    question = Consent.question(:newsletter)
    return false unless question.read == read

    subscribe chosen, source: :preferences, **question.to_consent
    true
  end

  # After two contacts became one: if either of them left a subject, it counts from then on.
  def keep_last_word
    subscriptions.current.find_each do |subscription|
      last = subscriptions.where(subject: subscription.subject, left_because: Subscription::FINAL, left_at: subscription.created_at..).order(:left_at).last
      subscription.leave last.left_because, at: last.left_at if last
    end
  end
end
