# Something the AI was asked about a record, and what it answered. It is never content: the part that
# asked reads one that a member accepted, and decides what to do with it.
#
#   proposal = expense.propose(:receipt_reading)
#   proposal.accept(by: Current.member)
class Proposal < ApplicationRecord
  include Claimable

  belongs_to :record, polymorphic: true
  belongs_to :decided_by, class_name: "Member", optional: true

  enum :decision, %w[accepted discarded].index_by(&:itself)

  # Answered, and nobody has said yes or no.
  scope :to_decide, -> { done.where(decision: nil) }

  before_validation -> { self.test_data = record.has_attribute?(:test_data) && record.test_data }, on: :create

  class << self
    # As with the photos: the jobs of the others are waiting for their turn.
    def carry_out_unfinished
      super if in_progress.where(claimed_at: Claimable::ABANDONED_AFTER.ago..).none?
    end
  end

  def carry_out_later = ProposalJob.perform_later(self)

  # The record says something else now than when it was sent.
  def outdated? = version.present? && version != task.version

  # Each says whether it was done. An answer about what the record no longer says cannot be accepted.
  def accept(by:) = decide("accepted", by) { !outdated? }
  def discard(by:) = decide("discarded", by) { true }

  def finish!(**) = super(**@received)

  private

  # Read again, because the record in memory can hold what somebody typed and did not save.
  def task = record_type.constantize.find(record_id).task_for(purpose)

  def work
    task = self.task
    settle version: task.version, sent: task.sent
    answer = task.ask
    @received = {answer: answer.content, model: answer.model, provider: answer.provider}
  end

  def decide(decision, member)
    with_lock do
      return false unless done? && self.decision.nil? && yield

      update! decision:, decided_by: member, decided_at: Time.current
    end
  end

  def incident_kind = "proposal_#{purpose}"
end
