# The newest of something that the site has. The activities have none until there are any.
class Block::List < Block
  FIELDS = %i[source count]
  SOURCES = %w[posts activities]
  COUNTS = %w[4 8 12]

  one_of :source, SOURCES
  one_of :count, COUNTS

  def nothing_to_show? = source == "activities"
  def posts = Post.listed.shown_in(I18n.locale).latest.for_list.limit(count.to_i)
end
