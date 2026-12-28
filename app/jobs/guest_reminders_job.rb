class GuestRemindersJob < ApplicationJob
  def perform
    GuestNotice.clear_away_late
    GuestNotice.prepare_reminders
    GuestNotice.ask_again_for_reminders
  end
end
