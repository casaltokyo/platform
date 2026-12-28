# The album of an activity is its gallery: a member picks the photos that go in it, says who took them and
# publishes them at the address of the activity.
module Album::Gallery
  extend ActiveSupport::Concern

  included do
    belongs_to :activity, optional: true
    belongs_to :published_by, class_name: "Member", optional: true

    normalizes :photographer, with: -> { it.squish.presence }

    validates :activity_id, uniqueness: true, allow_nil: true
    validates :photographer, length: {maximum: Album::LONGEST_PHOTOGRAPHER}

    after_save -> { photos.in_gallery.where(photographer: nil).includes(:photo_upload).find_each(&:follow_mark) }, if: :saved_change_to_photographer?

    scope :published, -> { where.not(published_at: nil) }
    scope :without_activity, -> { where(activity_id: nil) }
  end

  # offered are the photos that the member had on the page, and picked those of them that go in the gallery.
  # Others can have arrived meanwhile.
  def pick(picked, offered:, photographer:)
    transaction do
      next false unless update(photographer:)

      photos.choosable.where(id: offered).includes(:photo_upload).find_each { it.update! in_gallery: !it.in_gallery if it.in_gallery != it.id.in?(picked) }
      true
    end
  end

  def to_publish = photos.choosable.in_gallery.where(published_at: nil).in_order

  # What visitors see.
  def shown_photos = photos.listed.on_gallery_page.with_web_versions.in_order

  # photo_ids are those that the member had on the page. False while somebody who does not want to appear has to be
  # looked for in one of them.
  def publish(photo_ids:, by:)
    transaction do
      photos = to_publish.where(id: photo_ids).to_a
      next false if photos.empty? || !activity.visible? || PhotoCheck.missing(photos).any?

      now = Time.current
      show photos, since: now
      update! published_at: published_at || now, published_by: by
    end
  end

  def withdraw
    transaction do
      show photos.published.to_a, since: nil
      update! published_at: nil, published_by: nil
    end
  end

  # Its photos stay, as those of any album.
  def leave_activity
    transaction do
      photos.in_gallery.find_each { it.update! in_gallery: false }
      update! activity: nil, published_at: nil, published_by: nil
    end
  end

  private

  # All at once, because nobody else can write meanwhile.
  def show(photos, since:)
    Photo.where(id: photos).update_all(published_at: since, updated_at: Time.current)
    EdgePurge.ask photos.flat_map(&:purge_tags).uniq
  end
end
