class Public::CalendarsController < Public::BaseController
  def show
    @activities = Activity.listed.in_calendar(:public).shown_in(I18n.locale).upcoming.for_calendar
  end
end
