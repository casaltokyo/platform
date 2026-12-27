# The activities that a receipt most likely belongs to: the nearest ones in date, and before them one
# whose name says what was bought.
class Expense::Suggestions
  MOST = 2
  NEAR = 90.days
  # Shorter words, such as articles, are in every name.
  SHORTEST_WORD = 5

  def initialize(day:, bought:)
    @day, @bought = day, CatalanWords.new(bought.to_s)
  end

  def activities = near.sort_by { [named?(it) ? 0 : 1, distance(it), it.starts_at, it.id] }.first(MOST)

  private

  def near
    Activity.where(kind_name: Activity::Kind.names(&:page?)).not_cancelled.includes(:current_editions)
      .where(starts_at: ..(@day + NEAR).end_of_day, ends_at: (@day - NEAR).beginning_of_day..)
  end

  def named?(activity) = CatalanWords.split(activity.name.to_s).any? { it.length >= SHORTEST_WORD && @bought.include?(it) }

  # In days, and none while it lasts.
  def distance(activity) = [(activity.starts_at.to_date - @day).to_i, (@day - activity.ends_at.to_date).to_i, 0].max
end
