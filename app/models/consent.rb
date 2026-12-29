# One sentence that a person accepted in a form, with the edition of it that was on the screen, and that of
# the privacy policy when the sentence is about it. It counts while visitors read these same editions:
# when one of them changes, the person is asked again. One that is not proven was given by somebody who typed the
# address of the contact, so it holds for what was sent with it and never answers for the owner of the address.
# Whoever sends photos has no contact, and gives it as a PhotoSender.
class Consent < ApplicationRecord
  include Sensitive

  # What a form shows, and the identifiers that it sends back.
  Question = Data.define(:sentence, :edition, :policy) do
    def purpose = sentence.purpose
    delegate :html, to: :edition
    def editions = [edition, policy].compact
    def read = editions.map(&:id).join(" ")
    def to_consent = {sentence:, edition:, policy_edition: policy}
  end

  # The board has not published the sentence or the policy, so nobody can accept it.
  NotPublished = Class.new(StandardError)

  # Without one when it is the proof of a subscription and the person was deleted.
  belongs_to :contact, optional: true
  belongs_to :photo_sender, optional: true
  belongs_to :sentence, class_name: "LegalText"
  belongs_to :edition
  belongs_to :policy_edition, class_name: "Edition", optional: true

  validates :contact, presence: true, on: :create, unless: :photo_sender
  validates :form, presence: true

  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  class << self
    # The questions for a form, without those that the contact has accepted already. Pass a contact only when
    # the person is signed in: whoever types an address must not learn what its owner accepted.
    def missing(*purposes, contact: nil, language: I18n.locale)
      purposes.map { LegalText.of it }.reject { |sentence| contact&.consents&.where(sentence:, proven: true)&.includes(:edition, :policy_edition)&.any?(&:current?) }.map { question_of it, language }
    end

    # For a sentence that stands beside a button, without a box.
    def question(purpose, language: I18n.locale) = question_of(LegalText.of(purpose), language)

    def published?(purpose, language: I18n.locale)
      sentence = LegalText.of(purpose)
      [sentence, policy_of(sentence)].compact.all? { it.edition_for language }
    end

    # What the one box of a form sends when it is ticked: which editions stood beside it.
    def read_in(questions) = questions.map(&:read).join(" ")

    # False when the box was not ticked, or when a text has changed since the form was opened.
    def accepted?(questions, answer)
      read = questions.flat_map(&:editions).uniq
      answer.to_s == read_in(questions) && Edition.live.where(id: read).count == read.size
    end

    # False, and nothing is kept, when they were not accepted.
    def give(giver, questions, answer:, form:, proven: true)
      transaction do
        next false unless accepted?(questions, answer)

        questions.each { giver.consents.create! form:, proven:, **it.to_consent }
        true
      end
    end

    private

    def question_of(sentence, language)
      policy = policy_of(sentence)
      Question.new(sentence:, edition: edition_of(sentence, language), policy: policy && edition_of(policy, language))
    end

    def policy_of(sentence) = (LegalText.of("privacy") if sentence.about_privacy?)

    def edition_of(text, language)
      text.edition_for(language) or raise NotPublished, "#{text.purpose} is not published"
    end
  end

  def current? = [edition, policy_edition].compact.all?(&:live?)
end
