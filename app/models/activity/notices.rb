# What the guests of an activity have to be told. A change or a cancellation prepares it, and GuestNotice sends it.
module Activity::Notices
  extend ActiveSupport::Concern

  included do
    has_many :guest_notices, dependent: :destroy, inverse_of: :activity

    # Set by whoever saves what the guests have been told already.
    attr_accessor :guests_know

    after_save -> { prepare_change facts_before_save }, if: -> { saved_change_to_moved_at? && moved_at && !guests_know }
    after_save -> { cancelled? ? prepare_cancellation : prepare_after_taking_up }, if: -> { saved_change_to_cancelled_at? && !guests_know }
  end

  # For what the guests knew otherwise and no save of the activity shows, such as a venue whose address changed. They
  # have the same rights as when the activity goes to another one.
  def changed_from(facts_before)
    update_columns moved_at: Time.current, updated_at: Time.current
    prepare_change facts_before
  end

  def prepare_notice(kind, **)
    return if guest_notices.undecided.exists?(kind:) || (GuestNotice.recipients_of(self, kind).none? && !GuestNotice.families_hear?(self, kind))

    guest_notices.create!(kind:, **).ask_for_approval
  end

  def prepare_cancellation
    guest_notices.where(kind: %w[reminder details]).undecided.destroy_all
    guest_notices.change.undecided.each { it.tasks.undone.destroy_all }
    prepare_notice "cancellation"
  end

  private

  def facts_before_save
    GuestNotice::Facts.of(self, starts_at: starts_at_before_last_save, ends_at: ends_at_before_last_save, venue: Venue.find_by(id: venue_id_before_last_save))
  end

  # Also while it is cancelled, for when it is taken up again. before is what it was until now, unless the last change
  # was approved and reached nobody.
  def prepare_change(before)
    guest_notices.reminder.undecided.destroy_all if day_before(GuestNotice::REMIND_BEFORE).future?
    return if finished?

    if (waiting = guest_notices.change.undecided.first)
      waiting.follow_change before
    else
      last = guest_notices.change.newest_first.first
      before = last.before if last&.reached_nobody?
      prepare_notice "change", facts_before: before.to_column unless before.same?(GuestNotice::Facts.of(self))
    end
    guest_notices.undecided.where.not(kind: "message").find_each(&:tell_board_the_day_before)
  end

  def prepare_after_taking_up
    guest_notices.cancellation.undecided.destroy_all
    waiting = guest_notices.change.undecided.first
    waiting ? waiting.ask_for_approval : prepare_change(GuestNotice::Facts.of(self))
  end
end
