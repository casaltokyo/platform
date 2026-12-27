class Album < ApplicationRecord
  # As in Photo: one more can have arrived.
  before_destroy -> { photos.reset }

  has_many :photos, dependent: :destroy

  normalizes :name, with: -> { it.squish }

  validates :name, presence: true, length: {maximum: 100}

  # An album in a list, with its first photo or nil.
  Listed = Data.define(:album, :cover, :size)

  # The newest first. photos are the ones that count, such as Photo.choosable.
  def self.listed(photos)
    sizes = photos.group(:album_id).count
    covers = photos.with_web_versions.where(id: photos.group(:album_id).minimum(:id).values).index_by(&:album_id)
    order(id: :desc).map { Listed.new(album: it, cover: covers[it.id], size: sizes.fetch(it.id, 0)) }
  end
end
