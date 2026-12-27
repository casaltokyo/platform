class Gestio::PostsController < Gestio::RecordsController
  private

  def model = Post

  # First those that have no date yet: somebody is writing them.
  def in_order = Post.order(Post.arel_table[:published_at].desc.nulls_first, id: :desc)
  def fields = %i[author poster_id published_at]
end
