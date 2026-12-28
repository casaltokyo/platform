class Gestio::SocialPosts::PhotoChecksController < Gestio::BaseController
  # For the picture and the people that were on the page, which can be others by now.
  def create
    post = SocialPost.find(params[:social_post_id])
    photo = Photo.chosen(params[:photo_id]).first
    PhotoCheck.pass(post.activity, photo, Array(params[:people]), by: Current.member) if photo
    redirect_to gestio_activity_social_post_path(post.activity, fase: post.phase), status: :see_other
  end
end
