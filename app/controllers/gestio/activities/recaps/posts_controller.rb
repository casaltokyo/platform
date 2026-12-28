class Gestio::Activities::Recaps::PostsController < Gestio::BaseController
  include OneActivity

  def create
    post = Recap.find_by!(activity: @activity).begin_post(by: Current.member)
    redirect_to gestio_post_text_path(post, "ca"), status: :see_other
  end
end
