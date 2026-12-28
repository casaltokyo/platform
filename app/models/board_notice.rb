# Something worth telling the board. kind says what happened, and subject is the record it is about. The bot
# sends each one once to the channel of the board on Discord, in the words of BoardNotice::Kind.
#
# One with a due_at in the future waits until then. One that could not leave within a day, because the part was off
# or had no keys, is not sent any more: what it was about is still in the workspace.
class BoardNotice < ApplicationRecord
  include Claimable

  SENT_WITHIN = 1.day
  # What a channel takes at once. The rest follows a minute later.
  AT_ONCE = 5
  LONGEST_NONCE = 25

  belongs_to :subject, polymorphic: true

  validates :kind, inclusion: {in: ->(_) { Kind::ALL.keys }}

  scope :due, -> { pending.where(due_at: SENT_WITHIN.ago..Time.current) }
  scope :retryable, -> { failed.where(due_at: SENT_WITHIN.ago..) }

  def self.carry_out_unfinished
    unfinished.order(:due_at, :id).limit(AT_ONCE).each { CarryOutJob.perform_later it } if DiscordGateway.ready?(part: :discord)
  end

  # Only the job of every minute sends them, so that a morning with many stays below the limit of Discord.
  def carry_out_later
  end

  def carry_out = (super if DiscordGateway.ready?(part: :discord))

  # Discord has just taken one, so what failed is tried again.
  def finish!(**)
    super
    self.class.retryable.update_all state: "pending", attempts: 0
  end

  def message
    accounts = DiscordAccount.of(Kind[kind].people(subject))
    DiscordMessage.new [*accounts.map(&:mention), Kind[kind].sentence(subject)].join(" "), buttons: Kind[kind].buttons(subject), mentioned: accounts.map(&:outside_id)
  end

  private

  # One that nobody has to read any more says nothing about whether Discord works.
  def work_and_finish = (Kind[kind].waits?(subject) && !said_by_a_later_one?) ? super : settle(state: "done")

  # What waited, was dealt with and waits again before the first notice could leave.
  # The later one can have left already, or be waiting for another try.
  def said_by_a_later_one?
    later = self.class.where(kind:, subject:).where("id > ?", id)
    later.where(due_at: ..Time.current).or(later.where(attempts: 1..)).exists?
  end

  # By the nonce Discord recognises, for some minutes, one whose answer was lost.
  def work
    DiscordGateway.current(part: :discord).post message, nonce: id.delete("-").last(LONGEST_NONCE)
  end

  # One incident for all of them.
  def incident_key = model_name.name
end
