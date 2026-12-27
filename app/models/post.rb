class Post < ApplicationRecord
  include PubliclyShown
  include Editioned
  include Addressed

  shown_as "po"
  shown_by "public/posts#show", under: "/blog"
  self.untitled_address = "noticia"

  # The picture in the lists and in what social networks show. The page itself does not have it.
  belongs_to :poster, -> { listed.choosable }, class_name: "Photo", optional: true

  normalizes :author, with: -> { it.squish.presence }
  # The form for it has no seconds, and would change the date with every other setting.
  normalizes :published_at, with: -> { it.change(sec: 0) }

  # Without one it would disappear.
  validates :published_at, presence: true, if: -> { live_editions.any? }
  validates :author, length: {maximum: 100}

  scope :latest, -> { order(published_at: :desc, id: :desc) }
  scope :shown_in, ->(language) { where(hidden_at: nil, published_at: ..Time.current).with_live_edition(language) }
  scope :for_list, -> { includes(:live_editions, :current_address, poster: :web_versions) }

  # It appears by itself.
  after_save -> { EdgePurge.ask_at published_at, purge_tags }, if: -> { saved_change_to_published_at? && published_at&.future? }

  # Its first text goes out now, unless a date was chosen.
  def edition_published = published_at || update!(published_at: Time.current)

  def picture = poster

  def poster_id=(id)
    super(Photo.chosen(id.presence).first&.id)
  end

  private

  def shown_since = published_at

  def attributes_to_duplicate = super.merge(author:, poster_id:)
end
