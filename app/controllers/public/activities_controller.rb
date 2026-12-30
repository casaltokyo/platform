class Public::ActivitiesController < Public::BaseController
  include AtAddress
  include InPages

  # The next ones are all on the first page, and those that have finished take as many as they need.
  def index
    activities = Activity.listed.shown_in(I18n.locale)
    @past = one_page(activities.not_cancelled.past)
    @upcoming = (@page == 1) ? activities.upcoming.for_list : []
    @next = @upcoming.find { it.starts_at.future? && !it.cancelled? }
  end

  def show
  end
end
