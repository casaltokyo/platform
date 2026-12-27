# One request to Cloudflare to purge some tags. Cloudflare allows 5 a minute: 4 for everything, and
# the fifth for what the clock changes when an edit has just used the turn.
class EdgeRequest < ApplicationRecord
  include Claimable

  EVERY = 15.seconds
  A_MINUTE = 4
  CLOCK_EVERY = 1.minute
  MOST_TAGS = 100
  # Longer than the gateway waits to connect and for an answer.
  ANSWERED_WITHIN = 2.minutes
  KEPT_FOR = 1.day

  scope :sent_since, ->(time) { where("claimed_at > ?", time) }
  scope :ordinary, -> { where(by_clock: false) }

  class << self
    # One without an answer yet keeps the turn. Otherwise a Cloudflare that hangs would take every worker.
    def turn_free?(by_clock: false)
      requests = where(by_clock:)
      requests.sent_since((by_clock ? CLOCK_EVERY : EVERY).ago).or(requests.in_progress.sent_since(ANSWERED_WITHIN.ago)).none?
    end

    # New tags wait for a request that has not left yet. Otherwise they would take its turn each time.
    def room_for_another?(by_clock: false) = turn_free?(by_clock:) && where(by_clock:).unfinished.none?

    def next_turn
      return after_the_last if after_the_last.future?
      room_for_another? ? Time.current : EVERY.from_now
    end

    # As many as may leave until the next call, each in its turn. The tags that wait are looked at here
    # too, in case the job for them was lost.
    def carry_out_unfinished
      unfinished.order(:due_at).limit(A_MINUTE).each_with_index do |request, index|
        CarryOutJob.set(wait_until: after_the_last + index * (EVERY + 1.second)).perform_later request
      end
      EdgePurge.send_due
    end

    def forget_finished = done.where(updated_at: ..KEPT_FOR.ago).delete_all

    private

    def after_the_last = (ordinary.sent_since(EVERY.ago).maximum(:claimed_at)&.+ EVERY) || Time.current
  end

  # Also the first try needs a turn: its worker may come late, together with others.
  def claim
    transaction { self.class.turn_free?(by_clock:) && super }
  end

  # Cloudflare works again, so one purge of all the pages and files does the work of all the requests that failed.
  # Their rows stay for a while, because they used turns.
  def finish!(**)
    transaction do
      super
      EdgePurge.ask_for_everything if self.class.failed.update_all(state: "done", updated_at: Time.current).positive?
    end
  end

  private

  # Without a part: the site is purged when it goes off, too.
  def work = CloudflareGateway.current(part: nil).purge(tags)

  # What stops one request stops them all, so the board gets one incident.
  def incident_key = model_name.name
end
