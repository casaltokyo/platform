class Gestio::SocialPostsController < Gestio::BaseController
  def index
    @posts = SocialPost.current.includes(:drafts, activity: :current_editions)
    @to_take_down = SocialDraft.to_take_down.includes(social_post: {activity: :current_editions}).order(:takedown_asked_at)
  end

  def update
    post = SocialPost.find(params[:id])
    saved = post.save_settings(params.expect(social_post: [:photo_id]), read: params[:settings_read], by: Current.member)
    redirect_to gestio_activity_social_post_path(post.activity, fase: post.phase), status: :see_other, **(saved ? {notice: t(".saved")} : {alert: t(".changed")})
  end
end
