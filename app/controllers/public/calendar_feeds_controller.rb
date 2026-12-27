# The calendar that a phone or a computer subscribes to, with what the lists of the site show in the same
# language. It never answers "not found" while the site is on: an application would drop it.
class Public::CalendarFeedsController < Public::BaseController
  # Those that finished before are only on the site.
  PAST_FOR = 1.year

  def show
    render body: helpers.calendar_feed(activities), content_type: Mime[:ics]
  end

  private

  def activities
    return [] unless Activity.on_site?

    shown = Activity.listed.in_calendar(:public).shown_in(I18n.locale).for_calendar
    shown.not_cancelled.past.where(ends_at: PAST_FOR.ago..).to_a.reverse + shown.upcoming
  end
end
