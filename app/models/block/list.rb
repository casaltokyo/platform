class Block::List < Block
  FIELDS = %i[source count]
  SOURCES = %w[posts activities activities_and_posts]
  COUNTS = %w[4 8 12]

  one_of :source, SOURCES
  one_of :count, COUNTS

  # While the part is off its pages are not there. A list that has posts too goes on with those.
  def waits_for_part? = source == "activities" && !Part.on?(:activities)
  def nothing_to_show? = waits_for_part?

  def with_both? = source == "activities_and_posts"

  def activities
    @_activities ||= (source == "posts" || !Part.on?(:activities)) ? [] : Activity.listed.shown_in(I18n.locale).not_cancelled.upcoming.for_list.limit(count.to_i).load
  end

  # Those that fill the places after the activities.
  def posts
    @_posts ||= (source == "activities") ? [] : Post.listed.shown_in(I18n.locale).latest.for_list.limit(count.to_i - activities.size).load
  end
end
