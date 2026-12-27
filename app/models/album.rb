class Album < ApplicationRecord
  include PubliclyShown

  shown_as "al"

  # As in Photo: one more can have arrived.
  before_destroy -> { photos.reset }

  has_many :photos, dependent: :destroy

  normalizes :name, with: -> { it.squish }

  validates :name, presence: true, length: {maximum: 100}

  WithCover = Data.define(:album, :cover, :size)

  # photos are the ones that count, such as Photo.choosable.
  def self.with_covers(photos)
    sizes = photos.group(:album_id).count
    covers = photos.for_workspace.where(id: photos.group(:album_id).minimum(:id).values).index_by(&:album_id)
    order(id: :desc).map { WithCover.new(album: it, cover: covers[it.id], size: sizes.fetch(it.id, 0)) }
  end
end
