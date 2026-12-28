# What the guests of an activity have to be told. A change or a cancellation prepares it, and GuestNotice sends it.
module Activity::Notices
  extend ActiveSupport::Concern

  included do
    has_many :guest_notices, dependent: :destroy, inverse_of: :activity

    after_save -> { prepare_change facts_before_save }, if: -> { saved_change_to_moved_at? && moved_at }
    after_save -> { cancelled? ? prepare_cancellation : guest_notices.cancellation.undecided.destroy_all }, if: :saved_change_to_cancelled_at?
  end

  # What venue calls when it is the place itself that changed. The guests have the same rights as when the activity
  # goes to another one.
  def place_changed(facts_before)
    update_columns moved_at: Time.current, updated_at: Time.current
    prepare_change facts_before
  end

  # Unless one waits already for a member, or there is nobody to tell.
  def prepare_notice(kind, **)
    return if guest_notices.undecided.exists?(kind:) || GuestNotice.recipients_of(self, kind).none?

    guest_notices.create!(kind:, **).ask_for_approval
  end

  private

  def facts_before_save
    GuestNotice::Facts.of(self, starts_at: starts_at_before_last_save, ends_at: ends_at_before_last_save, venue: Venue.find_by(id: venue_id_before_last_save))
  end

  # Changed back before anybody was told, there is nothing to tell.
  def prepare_change(before)
    guest_notices.reminder.undecided.destroy_all if day_before(GuestNotice::REMIND_BEFORE).future?
    return if cancelled? || finished?

    prepare_notice "change", facts_before: before.to_column
    guest_notices.change.undecided.find_each { it.destroy! if it.before.same?(GuestNotice::Facts.of(self)) }
  end

  def prepare_cancellation
    guest_notices.undecided.where(kind: %w[change reminder]).destroy_all
    prepare_notice "cancellation"
  end
end
