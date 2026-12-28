class GuestRemindersJob < ApplicationJob
  def perform
    GuestNotice.clear_away_late
    GuestNotice.prepare_reminders
  end
end
