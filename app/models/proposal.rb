# Something the AI was asked about a record, and what it answered. It is never content: the part that
# asked reads one that a member accepted, and decides what to do with it.
#
#   proposal = expense.propose(:receipt_reading)
#   proposal.accept(by: Current.member)
class Proposal < ApplicationRecord
  include Claimable

  self.one_at_a_time = true

  belongs_to :record, polymorphic: true
  belongs_to :decided_by, class_name: "Member", optional: true

  # A message is in it as somebody wrote it.
  encrypts :sent, :answer, support_unencrypted_data: true

  enum :decision, %w[accepted discarded].index_by(&:itself)

  validates :decided_by, presence: true, if: :accepted?

  # Answered, and nobody has said yes or no.
  scope :to_decide, -> { done.where(decision: nil) }

  before_validation -> { self.test_data = record.has_attribute?(:test_data) && record.test_data }, on: :create

  def carry_out_later = ProposalJob.perform_later(self)

  # The record says something else now than when it was sent.
  def outdated? = version.present? && version != task.version

  # Whether what was sent as this file is still the one that is there.
  def about_file?(name, blob) = sent.dig("files", name.to_s) == blob&.checksum

  # Each says whether it was done. An answer about what the record no longer says cannot be accepted.
  def accept(by:) = decide("accepted", by) { !outdated? }
  def discard(by:) = decide("discarded", by) { true }

  def finish!(**)
    # In one step, or a worker that dies in between leaves an answer that nobody made use of.
    transaction do
      super(**@received)
      # An error here must not pay for another answer.
      Rails.error.handle { transaction(requires_new: true) { record.proposal_answered self } } unless decision
    end
  end

  private

  # Read again, because the record in memory can hold what somebody typed and did not save.
  def task = record_type.constantize.find(record_id).task_for(purpose)

  def work
    # In one step, or somebody who changes the record and asks again in between gets this one, with the old text.
    task = transaction do
      self.task.tap { settle version: it.version, sent: it.sent } unless superseded?
    end
    return give_way unless task

    answer = task.ask
    @received = {answer: answer.content, model: answer.model, provider: answer.provider}
  rescue ApplicationGateway::Refused
    # Nobody waits for this one any more, so the board does not have to hear that it failed.
    superseded? ? give_way : raise
  end

  def give_way = @received = {decision: "discarded", decided_at: Time.current}

  # Asked again after this one left, or not needed any more: a new try would pay for an answer that nobody reads.
  def superseded?
    self.class.where(record_type:, record_id:, purpose:).where("id > ?", id).exists? || !record.waits_for?(self)
  end

  def decide(decision, member)
    with_lock do
      return false unless done? && self.decision.nil? && yield

      update! decision:, decided_by: member, decided_at: Time.current
    end
  end

  def incident_kind = "proposal_#{purpose}"
end
