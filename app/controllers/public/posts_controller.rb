class Public::PostsController < Public::BaseController
  include AtAddress

  IN_A_LIST = 12

  def index
    posts = Post.listed.shown_in(I18n.locale)
    @page = request.path_parameters.fetch(:page, 1).to_i
    @pages = [posts.count.ceildiv(IN_A_LIST), 1].max
    not_found if @page > @pages

    @posts = posts.latest.for_list.limit(IN_A_LIST).offset((@page - 1) * IN_A_LIST)
  end

  def show
  end

  private

  # The lists of the two languages do not have the same posts, nor the same number of pages.
  def languages_here = (@page.to_i > 1) ? [I18n.locale] : super
end
