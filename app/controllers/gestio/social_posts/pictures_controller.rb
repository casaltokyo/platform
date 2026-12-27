class Gestio::SocialPosts::PicturesController < Gestio::BaseController
  def show
    post = SocialPost.find(params[:social_post_id])
    network = SocialDraft::NETWORKS[params[:network]]
    # The page can be older than a refusal, or than the picture that somebody else has chosen.
    not_found unless network && post.picture&.id == params[:photo] && post.picture_ready?

    picture = SocialDraft::Picture.new(post.picture, network)
    send_data picture.to_jpeg, type: "image/jpeg", filename: picture.filename, disposition: params[:download] ? "attachment" : "inline"
  end
end
