class Gestio::Activities::SocialPostsController < Gestio::BaseController
  before_action -> { @activity = Activity.find(params[:activity_id]) }

  def show
    @posts = @activity.social_posts.to_a
    @post = @posts.find { it.phase == params[:fase] } || @posts.last
  end

  def create
    @activity.prepare_social_post
    redirect_to gestio_activity_social_post_path(@activity), status: :see_other
  end
end
