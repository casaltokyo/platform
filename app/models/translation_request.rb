# The text of a record in one language, asked of the assistant. There is one row for each record and
# language, however many times somebody asks. The answer goes into the draft by itself, on behalf of whoever
# asked, and publishing the draft is what approves it.
#
#   post.ask_for_translation("ja", seen: post.newest_edition("ja")&.mark, by: Current.member)
class TranslationRequest < ApplicationRecord
  include HasProposals

  belongs_to :owner, polymorphic: true
  belongs_to :asked_by, class_name: "Member"

  validates :language, inclusion: Edition::LANGUAGES

  before_validation -> { self.test_data = owner.test_data }, on: :create

  def source = owner.source_in_other_language(language)

  # Without a source it asks for nothing, which is refused.
  def given_for(_purpose) = {into: language, texts: source&.texts || {}}

  # seen is the mark of the text that the answer may take the place of. False when there is nothing to translate.
  def ask(seen:, by:)
    with_lock do
      next false if given_for(:translation)[:texts].empty?

      update! seen:, asked_by: by
      give_up_earlier by
      propose :translation
    end
  end

  # Nil when nobody has to know anything: it was never asked, or somebody has dealt with the answer.
  def stage
    proposal = latest
    if proposal.nil?
      nil
    elsif working?
      "working"
    elsif proposal.failed?
      ("failed" if incident)
    elsif proposal.accepted?
      stage_of_accepted(proposal)
    elsif proposal.discarded?
      nil
    else
      return "outdated" if proposal.outdated?

      (owner.newest_edition(language)&.mark.to_s == seen.to_s) ? "not_written" : "waiting"
    end
  end

  def working? = !!latest&.then { it.pending? || it.in_progress? }

  def latest = proposals.max_by(&:id)
  def incident = latest&.incidents&.unsolved&.first

  # Somebody who wrote there meanwhile is not overwritten: the answer waits for a member. One that was
  # asked for again gives way to the next.
  def proposal_answered(proposal)
    return proposal.discard(by: asked_by) unless proposal == reload.latest

    put_in_draft proposal, seen:, by: asked_by
  rescue Edition::Conflict
  end

  # False when the source is another by now, or somebody has decided. Raises Edition::Conflict when the
  # text in this language is not the one that was seen.
  def put_in_draft(proposal, seen:, by:)
    transaction(requires_new: true) do
      lock!
      next false unless proposal.accept(by:)

      from = source
      words = Assistant::Translation.texts_in(proposal.answer)
      draft = owner.save_translation(language, from:, seen:, by:, **from.contents_with(words))
      update! seen: draft.mark
    end
  end

  private

  def stage_of_accepted(proposal)
    newest = owner.newest_edition(language)
    if newest&.mark != seen
      nil
    elsif newest.draft?
      "in_draft"
    elsif newest.outdated? && !proposal.outdated?
      "same_as_live"
    end
  end

  def give_up_earlier(member)
    proposals.to_decide.each { it.discard by: member }
    Incident.unsolved.where(record: proposals.failed).find_each(&:close)
  end
end
