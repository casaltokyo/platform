# A picture of an album. The original stays private, and visitors get its web versions, which the row's
# work makes in the background.
class Photo < ApplicationRecord
  # Before Claimable, so that the file is on the disk when the work starts.
  has_one_attached :original

  include Claimable
  include PubliclyShown

  shown_as "fo"

  # Holding back does not take away what is public already.
  before_update -> { raise ArgumentError, "Only a new photo can be held back" }, if: -> { held_at_changed? from: nil }
  # One that was uploaded meanwhile must not stop the deletion, so the list is read again.
  before_destroy -> { web_versions.reset }

  belongs_to :album
  has_many :web_versions, dependent: :destroy

  normalizes :description_ca, :description_ja, with: -> { it.squish.presence }

  validates :description_ca, :description_ja, length: {maximum: 500}
  validate { errors.add :base, @arrival.refusal if @arrival&.refusal }
  validates :original, :width, :height, presence: true, unless: -> { @arrival&.refusal }

  # Held back until a member has looked at it. It has no web versions, so nothing public.
  scope :held, -> { where.not(held_at: nil) }
  scope :due, -> { pending.where(due_at: ..Time.current, held_at: nil) }

  # The page has something to say about them: ready, failed or stuck.
  scope :settled, -> { where.not(ready_at: nil).or(failed).or(done.where(id: WebVersion.where(key: PublicFile.failed.select(:key)).select(:photo_id))) }

  scope :in_order, -> { order(:id) }
  scope :with_web_versions, -> { includes(:web_versions) }
  # In the workspace a photo without a description is named by its file.
  scope :for_workspace, -> { with_web_versions.with_attached_original }

  # Which photos a member may choose, in every part of the platform. The picker offers these, and
  # chosen reads back these and no others. One whose sizes failed is among them: the picker says so, a
  # page leaves it out, and it appears when a new try works. A rule about who may appear in a picture goes here.
  scope :choosable, -> { where(held_at: nil) }

  class << self
    # The photos behind the identifiers that the picker gives back, in the same order.
    def chosen(ids) = choosable.in_order_of(:id, Array(ids))

    # The jobs of the others are waiting for their turn behind the one that is being worked on.
    def carry_out_unfinished
      super if in_progress.where(claimed_at: Claimable::ABANDONED_AFTER.ago..).none?
    end
  end

  # Takes an uploaded file. A file that is refused leaves the reason in the errors.
  def picture=(upload)
    @arrival = Arrival.new(upload.path, upload.original_filename)
    return if @arrival.refusal

    assign_attributes width: @arrival.width, height: @arrival.height
    self.original = {io: File.open(upload.path, "rb"), filename: upload.original_filename, content_type: @arrival.content_type,
                     identify: false, metadata: {analyzed: true}}
  end

  def carry_out_later = PhotoProcessingJob.perform_later(self)

  def release
    update! held_at: nil
    carry_out_later
  end

  # Every web version can be opened by visitors. The work is done a little before, when the copies are
  # still on their way to R2.
  def ready? = ready_at.present?

  def waiting? = !ready? && !failed?

  # The sizes are made, but one cannot get to R2. It becomes ready by itself if that is solved.
  def stuck? = done? && !ready? && PublicFile.failed.exists?(key: keys)

  def finish!(**)
    transaction do
      super
      become_ready
    end
  end

  # Called when the work ends and when each copy arrives, because either can be the last. It is a
  # saved change, so that a page kept without the photo can follow.
  def become_ready
    return if ready? || !done?

    web_versions.reset
    update! ready_at: Time.current if PublicFile.done.where(key: keys).count == keys.size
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

  def keys = web_versions.map(&:key)

  def versions_to_show = ready? ? web_versions : []

  # Anew each time: an earlier try may have stopped halfway.
  def work
    web_versions.destroy_all
    original.open { WebVersion.make_all self, it.path }
  end
end
