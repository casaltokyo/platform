class Block::List < Block
  FIELDS = %i[source count]
  SOURCES = %w[posts activities]
  COUNTS = %w[4 8 12]

  one_of :source, SOURCES
  one_of :count, COUNTS

  def of_activities? = source == "activities"

  # While the part is off its pages are not there.
  def waits_for_part? = of_activities? && !Part.on?(:activities)
  def nothing_to_show? = waits_for_part?

  def activities = Activity.listed.shown_in(I18n.locale).not_cancelled.upcoming.for_list.limit(count.to_i)
  def posts = Post.listed.shown_in(I18n.locale).latest.for_list.limit(count.to_i)
end
