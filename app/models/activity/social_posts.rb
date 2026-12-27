# What each phase of an activity gives to post on the social networks.
module Activity::SocialPosts
  extend ActiveSupport::Concern

  included do
    has_many :social_posts, -> { in_order }, dependent: :destroy, inverse_of: :activity
    has_many :photo_checks, dependent: :delete_all

    before_destroy :stay_with_photos_to_take_down, prepend: true

    scope :with_social_drafts, -> { where(kind_name: Activity::Kind.names(&:social_drafts)) }
  end

  # Each phase prepares its own. An activity that was announced before its kind had any, or that was imported, has
  # none until a member asks for them.
  def prepare_social_post
    social_posts.find_or_create_by!(phase:) if can_have_social_post?
  end

  def can_have_social_post? = kind.social_drafts && !tentative?

  def social_post = social_posts.find { it.phase == phase }

  private

  def stay_with_photos_to_take_down
    return if SocialDraft.to_take_down.where(social_post: social_posts).none?

    errors.add :base, :photos_to_take_down, message: self.class.refusal(:photos_to_take_down).call
    throw :abort
  end
end
