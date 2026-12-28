class Album < ApplicationRecord
  # More would not be readable in the smallest size.
  LONGEST_PHOTOGRAPHER = 40

  include PubliclyShown
  include Importable
  include Gallery

  shown_as "al"

  # As in Photo: one more can have arrived.
  before_destroy -> { photos.reset }

  has_many :photos, dependent: :destroy

  normalizes :name, with: -> { it.squish }

  validates :name, presence: true, length: {maximum: 100}

  scope :with_held_photos, -> { where(id: Photo.held.select(:album_id)) }

  # shown are the photos that a member had on the screen. One that is refused goes also when somebody else
  # has let it through meanwhile, and with every other photo of the site that is the same picture.
  def look_through(shown:, refused:)
    transaction do
      Photo.same_picture_as(photos.where(id: refused)).find_each(&:destroy!)
      photos.held.where(id: shown).includes(:photo_upload).find_each(&:release)
    end
  end

  WithCover = Data.define(:album, :cover, :size)

  # photos are the ones that count, such as Photo.choosable.
  def self.with_covers(photos)
    sizes = photos.group(:album_id).count
    covers = photos.for_workspace.where(id: photos.group(:album_id).minimum(:id).values).index_by(&:album_id)
    order(id: :desc).map { WithCover.new(album: it, cover: covers[it.id], size: sizes.fetch(it.id, 0)) }
  end
end
