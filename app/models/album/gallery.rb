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

  # The photos of another gallery, which goes. Those that were in it wait for the next publish, because one picture can
  # be in both, and there can be more people to look for now.
  def take_in(other)
    transaction do
      keep_credits_apart_from other
      EdgePurge.ask other.photos.flat_map(&:purge_tags).uniq
      other.photos.update_all album_id: id, published_at: nil, updated_at: Time.current
      other.imported_records.update_all record_id: id, updated_at: Time.current
      other.destroy!
      photos.reset
    end
  end

  # They wait for a member to look, and for the next publish.
  def hide_those_to_look_at
    show PhotoCheck.missing(photos.published.to_a).map(&:photo), since: nil
  end

  # Its photos stay, as those of any album.
  def leave_activity
    transaction do
      photos.in_gallery.find_each { it.update! in_gallery: false }
      update! activity: nil, published_at: nil, published_by: nil
    end
  end

  protected

  # What the album says of all of them, written in each. Nobody has said who took one that somebody sent.
  def write_credits
    photos.where(photographer: nil).where.missing(:photo_upload).find_each { it.update! photographer: } if photographer
  end

  private

  # A photo without a credit of its own would get the one of this album.
  def keep_credits_apart_from(other)
    return if photographer == other.photographer

    other.write_credits
    return if other.photographer

    write_credits
    update! photographer: nil
  end

  # All at once, because nobody else can write meanwhile.
  def show(photos, since:)
    Photo.where(id: photos).update_all(published_at: since, updated_at: Time.current)
    EdgePurge.ask photos.flat_map(&:purge_tags).uniq
  end
end
