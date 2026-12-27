# What the Casal posts on the social networks when an activity enters a phase: one picture, and a text for each
# network and language. The platform publishes nothing there. A member copies it, and says that it is posted.
class SocialPost < ApplicationRecord
  # How long a recap waits in the list to be posted.
  RECAP_WAITS = 2.months

  belongs_to :activity
  # Nil while nobody has chosen one: see picture.
  belongs_to :photo, -> { choosable }, optional: true
  has_many :drafts, -> { in_order }, class_name: "SocialDraft", dependent: :destroy, inverse_of: :social_post

  enum :phase, Activity.phases.keys.without("tentative").index_by(&:itself), validate: true

  before_validation -> { self.test_data = activity.test_data }, on: :create
  after_create :write_drafts

  # Those of the phase in which each activity is now, while there is still something to post about it.
  scope :current, -> {
    joins(:activity).where("social_posts.phase = activities.phase").merge(Activity.with_social_drafts.not_cancelled.where(hidden_at: nil))
      .merge(Activity.where.not(ends_at: ..Time.current).or(Activity.recap.where(ends_at: RECAP_WAITS.ago..)))
      .order("activities.starts_at", :id)
  }
  scope :in_order, -> { in_order_of(:phase, phases.keys) }

  def photo_id=(id)
    super(Photo.chosen(id.presence).first&.id)
  end

  # The one that a member chose. Until then, the poster, and for a recap the first photo of its text.
  def picture = photo || (recap? ? activity.edition_for("ca")&.then { first_photo_of it } : activity.poster)

  def photo_check = picture && PhotoCheck.of(activity, picture)

  # Whether the picture can leave: its sizes are made, and nobody has to look at who is in it.
  def picture_ready? = !!picture&.ready? && !photo_check.needed?

  # What the texts lead to can be opened.
  def page_open? = Activity.on_site? && activity.visible?

  private

  def first_photo_of(edition) = edition.shown_blocks.flat_map(&:photo_ids).filter_map { edition.photos[it] }.first

  def write_drafts
    SocialDraft::NETWORKS.each_key { |network| Edition::LANGUAGES.each { drafts.create! network:, language: it } }
  end
end
