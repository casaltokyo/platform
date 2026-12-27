# One of the two calendars of the Casal at Google, public or board, which only the platform writes. The
# work compares the whole calendar with the activities and writes what is different, so it does not matter
# what changed, how often it is asked for, or what a try that failed had written already.
#
# An event that somebody of the board added by hand is not ours and stays.
class GoogleCalendar < ApplicationRecord
  include Claimable

  NAMES = %w[public board]

  # Some saves in a row are one piece of work.
  GATHERS_FOR = 10.seconds

  has_many :repairs, -> { order(created_at: :desc) }, class_name: "CalendarRepair", dependent: :destroy, inverse_of: :google_calendar

  validates :name, inclusion: NAMES

  class << self
    # In the transaction of the change. One that is waiting has not looked at the activities yet and will
    # see this change too. One that is at work may have looked already, and starts again when it ends.
    def ask(**changes)
      return unless Part.on?(:calendars)

      at = {due_at: GATHERS_FOR.from_now, updated_at: Time.current, **changes}
      transaction do
        (NAMES - pluck(:name)).each { create!(name: it, **at) }
        in_progress.update_all(at)
        where(state: %w[done failed]).start_again(**at)
        pending.update_all(changes) if changes.any?
      end
    end

    # Each night. What differs then was changed by hand at Google, or could not be written before.
    def check = ask(check_asked_at: Time.current)
  end

  def label = I18n.t(name, scope: "gestio.calendars.names", locale: :ca)

  def finish!(**)
    super(state: Arel.sql("CASE WHEN due_at > claimed_at THEN 'pending' ELSE 'done' END"), attempts: 0, written_at:, **)
  end

  # What somebody changed while it was at work would wait for the night if the row stayed as failed.
  def give_back(error)
    super
    self.class.failed.where(id:).where("due_at > claimed_at").start_again
  end

  private

  def work
    # Nothing is asked of Google while the part is off, and switching it on asks for this again.
    return unless Part.on?(:calendars)

    written = []
    begin
      write_differences GoogleCalendarGateway.current(part: :calendars), written
    ensure
      # Also what was done before an error: the next try no longer finds it.
      repairs.create! repaired: written if written.any? && check_asked_at
    end
    self.written_at = claimed_at
  end

  # From now on a difference is a change of ours. One that was asked for meanwhile is still to be done.
  def end_check = self.class.where(id:, check_asked_at:).update_all(check_asked_at: nil)

  # An event that Google does not accept leaves the others right.
  def write_differences(gateway, written)
    there = gateway.events(name).index_by(&:id)
    wanted = CalendarEvent.wanted_in(name).index_by(&:id)
    refusal = nil

    there.except(*wanted.keys).each_value do |event|
      gateway.remove name, event
      written << {title: event.title, how: "removed"}
    end

    wanted.each_value do |event|
      next if there[event.id] == event

      gateway.write name, event, there: there.key?(event.id)
      written << {title: event.title, how: there.key?(event.id) ? "changed" : "added"}
    rescue GoogleCalendarGateway::NotAccepted => error
      refusal ||= error
    end

    end_check
    raise refusal if refusal
  end
end
