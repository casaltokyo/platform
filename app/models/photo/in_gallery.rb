# A photo in the gallery of an activity, which is its album. Its web versions carry the logo and the name of the
# photographer, and the original stays as it is.
module Photo::InGallery
  extend ActiveSupport::Concern

  included do
    normalizes :photographer, with: -> { it.squish.presence }

    validates :photographer, length: {maximum: Album::LONGEST_PHOTOGRAPHER}

    before_save -> { self.published_at = nil }, unless: :in_gallery?
    after_save :follow_mark, if: -> { saved_change_to_in_gallery? || saved_change_to_photographer? }, unless: :previously_new_record?

    scope :in_gallery, -> { where(in_gallery: true) }
    scope :published, -> { in_gallery.where.not(published_at: nil) }
    # One appears when its web versions have the logo.
    scope :on_gallery_page, -> { published.where.not(mark: nil) }
  end

  # The one that it is a photo of, as far as anybody has said.
  delegate :activity, to: :album

  # Whoever sent one is not the photographer of the others, and is named only when a member writes it.
  def album_photographer = (album.photographer unless photo_upload)

  def credit = photographer || album_photographer

  # Makes the web versions again when they do not say what they should.
  def follow_mark
    return if held_at || (done? && mark == mark_to_make&.words)

    # Also from the worker that is making them now with the mark of before.
    self.class.where(id:).start_again claimed_at: nil
    ActiveRecord.after_all_transactions_commit { carry_out_later }
  end

  private

  def mark_to_make = (Photo::Mark.new(credit) if in_gallery?)
end
