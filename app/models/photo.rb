# A picture of an album. The original stays private, and visitors get its web versions, which the row's
# work makes in the background.
class Photo < ApplicationRecord
  # Before Claimable, so that the file is on the disk when the work starts.
  has_one_attached :original
  # What a member sees of one that is held back, instead of an original of many megabytes.
  has_one_attached :preview

  include Claimable
  include PubliclyShown
  include Importable
  include InGallery

  self.one_at_a_time = true

  shown_as "fo"

  before_create :make_preview
  # Holding back does not take away what is public already.
  before_update -> { raise ArgumentError, "Only a new photo can be held back" }, if: -> { held_at_changed? from: nil }
  # One that was uploaded meanwhile must not stop the deletion, so the list is read again.
  before_destroy -> { web_versions.reset }
  # Before it is taken out of them.
  before_destroy -> { SocialDraft.posted.where(photo: self).find_each(&:ask_to_take_down) }

  before_destroy -> { PhotoUpload.find_by(photo: self)&.photo_gone }

  belongs_to :album

  invented_with :album
  has_one :photo_upload
  has_many :web_versions, dependent: :destroy
  has_many :social_posts, dependent: :nullify
  has_many :social_drafts, dependent: :nullify
  has_many :photo_checks, dependent: :delete_all

  normalizes :description_ca, :description_ja, with: -> { it.squish.presence }

  validates :description_ca, :description_ja, length: {maximum: 500}
  validate { errors.add :base, @arrival.refusal if @arrival&.refusal }
  validates :original, :width, :height, presence: true, unless: -> { @arrival&.refusal }

  # Held back until a member has looked at it. It has no web versions, so nothing public.
  scope :held, -> { where.not(held_at: nil) }
  scope :due, -> { pending.where(due_at: ..Time.current, held_at: nil) }

  scope :settled, -> { done.or(failed) }

  scope :in_order, -> { order(:id) }
  scope :with_web_versions, -> { includes(:web_versions) }
  # In the workspace a photo without a description is named by its file.
  scope :for_workspace, -> { with_web_versions.with_attached_original.with_attached_preview }

  # Which photos a member may choose, in every part of the platform. The picker offers these, and
  # chosen reads back these and no others. One whose sizes failed is among them: the picker says so, a
  # page leaves it out, and it appears when a new try works. Who may appear in one is asked by PhotoCheck.
  scope :choosable, -> { where(held_at: nil) }

  class << self
    # One picture can have been uploaded more than once.
    def same_picture_as(photos)
      joins(:original_blob).where(active_storage_blobs: {checksum: photos.joins(:original_blob).pluck("active_storage_blobs.checksum")})
    end

    def same_picture_as_file(blob) = joins(:original_blob).where(active_storage_blobs: {checksum: blob.checksum})

    # The photos behind the identifiers that the picker gives back, in the same order.
    def chosen(ids) = choosable.kept(ids)

    # Also those held back, for what is edited: saving a text must not take away its photos that wait.
    def kept(ids) = in_order_of(:id, Array(ids))
  end

  # Takes an uploaded file. A file that is refused leaves the reason in the errors.
  def picture=(upload)
    arrive(upload.path, upload.original_filename) do
      {io: upload.tempfile, filename: upload.original_filename, content_type: @arrival.content_type, identify: false, metadata: {analyzed: true}}
    end
  end

  # A file that is on the disk already, which others can share.
  def blob=(blob)
    arrive(blob.service.path_for(blob.key), blob.filename.to_s) { blob }
  end

  # Whoever saves a photo in a longer transaction calls it before: it takes a second for a large picture,
  # and nobody else could write meanwhile. The file is on the disk before the row says that it is.
  def make_preview
    self.preview = ActiveStorage::Blob.create_and_upload!(**@arrival.preview) if held_at && @arrival && !@arrival.refusal && !preview.attached?
  end

  def carry_out_later = PhotoProcessingJob.perform_later(self)

  def release
    update! held_at: nil
    preview.purge_later
    carry_out_later
    photo_upload&.carry_out_later
  end

  # Every web version is on the disk, where visitors get it. Those of before stay until the new ones are made.
  def ready? = done? || versions_to_show.any?

  def waiting? = !ready? && !failed?

  # Claimable writes the state without callbacks, and a page may be stored without the photo.
  def finish!(**)
    transaction do
      super(**, mark: @mark&.words)
      WebVersion.replace_all self
      web_versions.reset
      EdgePurge.ask purge_tags
    end
  end

  # From narrow to wide, without the one for social networks. None until the photo is ready.
  def page_versions = versions_to_show.reject(&:social?).sort_by(&:width)

  def description(locale = I18n.locale) = {ca: description_ca, ja: description_ja}[locale]

  # The address of one size: thumbnail, medium, large, full or social. A small original has only the
  # sizes up to its own, and then the largest of those answers. Nil until the photo is ready.
  def address(size)
    version = versions_to_show.find { it.name == size.to_s }
    version ||= page_versions.last unless size.to_sym == :social
    version&.address
  end

  private

  def arrive(path, name)
    @arrival = Arrival.new(path, name)
    return if @arrival.refusal

    assign_attributes width: @arrival.width, height: @arrival.height
    self.original = yield
  end

  def versions_to_show = web_versions.reject(&:waiting)

  # Anew each time: an earlier try may have stopped halfway.
  def work
    @mark = mark_to_make
    original.open { WebVersion.make_all self, it.path, mark: @mark }
  end
end
