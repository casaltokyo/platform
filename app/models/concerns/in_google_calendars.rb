# A model whose changes are seen in the two calendars of Google. update_all and the like ask for nothing,
# and neither does what is saved in an import: follow them with GoogleCalendar.ask, or leave it to the check
# of each night.
module InGoogleCalendars
  extend ActiveSupport::Concern

  included do
    after_save -> { GoogleCalendar.ask }, if: -> { saved_changes? && changes_calendars? }, unless: -> { EdgeTags.importing }
    after_destroy -> { GoogleCalendar.ask }, if: :changes_calendars?, unless: -> { EdgeTags.importing }
  end

  private

  def changes_calendars? = true
end
