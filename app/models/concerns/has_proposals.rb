# A record that the AI can be asked about. No other record has a way to it.
#
#   class Expense < ApplicationRecord
#     include HasProposals
#     has_one_attached :receipt
#
#     def given_for(purpose) = {receipt:}
#   end
#
# given_for(purpose) gives the task what it needs, read from the record each time: a proposal is outdated
# when it gives something else than before.
module HasProposals
  extend ActiveSupport::Concern

  included do
    has_many :proposals, as: :record, dependent: :destroy

    # One that was asked for meanwhile must not stay behind.
    before_destroy -> { proposals.reset }, prepend: true
  end

  # One that waits reads the record when its turn comes, so it answers this too. So does the one that is on
  # its way, unless the record changed after it left. The lock keeps a deletion from passing in between.
  def propose(purpose)
    with_lock do
      task_for purpose
      latest = proposals.where(purpose:).order(:id).last
      next latest if latest&.pending? || (latest&.in_progress? && !latest.outdated?)

      proposals.create!(purpose:)
    end
  end

  # For a record that says something else by now.
  def discard_undecided_proposals(by:)
    proposals.to_decide.find_each { it.discard by: }
    true
  end

  # For when a person has done what the assistant could not.
  def close_incidents_of_failed_proposals
    Incident.unsolved.where(record: proposals.failed).find_each(&:close)
    true
  end

  # Before asking for another one.
  def give_up_earlier_proposals(by:)
    discard_undecided_proposals(by:)
    close_incidents_of_failed_proposals
  end

  # Called once with each proposal that has its answer, for a record that does something with it by itself.
  def proposal_answered(proposal)
  end

  # False leaves out one that has no answer yet, without an incident.
  def waits_for?(_proposal) = true

  # For a record whose texts are not always of the same kind.
  def kind_for(task) = task.kind

  def task_for(purpose)
    raise ArgumentError, "A #{self.class.name} never goes to the assistant" if Assistant.off_limits? self.class

    task = Assistant.task(purpose)
    given = given_for(purpose.to_sym)
    # The files of another record would stay when this one is deleted.
    given.slice(*task.files).each_value { raise ArgumentError, "The file is not of this record" unless it.record == self }
    task.new given, kind_for(task)
  end
end
