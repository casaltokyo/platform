class Public::PostsController < Public::BaseController
  include AtAddress
  include InPages

  def index
    @posts = one_page(Post.listed.shown_in(I18n.locale).latest)
  end

  def show
  end
end
