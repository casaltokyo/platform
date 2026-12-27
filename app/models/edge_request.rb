# One request to Cloudflare to purge some tags. Cloudflare allows 5 a minute: 4 for everything, and
# the fifth for what the clock changes when an edit has just used the turn.
class EdgeRequest < ApplicationRecord
  include Claimable

  EVERY = 15.seconds
  CLOCK_EVERY = 1.minute
  MOST_TAGS = 100
  KEPT_FOR = 1.day

  # One that no worker has yet counts from when it was written.
  scope :sent_since, ->(time) { where("coalesce(claimed_at, created_at) > ?", time) }
  scope :ordinary, -> { where(by_clock: false) }

  class << self
    def turn_free? = ordinary.sent_since(EVERY.ago).none?
    def clock_turn_free? = turn_free? || where(by_clock: true).sent_since(CLOCK_EVERY.ago).none?

    def next_turn
      last = ordinary.sent_since(EVERY.ago).map { it.claimed_at || it.created_at }.max
      last ? last + EVERY : Time.current
    end

    # The tags that wait are looked at here too, every minute, in case the job for them was lost.
    def carry_out_unfinished
      super
      EdgePurge.send_due
    end

    def forget_finished = done.where(updated_at: ..KEPT_FOR.ago).delete_all
  end

  # Another try needs a turn like any other request. Without one it waits for the next minute.
  def claim
    return super if attempts.zero?

    transaction do
      self.class.turn_free? && super().tap { update_columns by_clock: false if it }
    end
  end

  private

  # Without a part: the site is purged when it goes off, too.
  def work = CloudflareGateway.current(part: nil).purge(tags)
end
