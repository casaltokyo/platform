# A file that visitors may open, such as a programme in PDF or a video. Texts point at it, and those
# that were published never change, so it goes only when a member deletes it here.
class SiteFile < ApplicationRecord
  VIDEOS = %w[video/mp4]
  DOCUMENTS = %w[
    application/pdf application/vnd.openxmlformats-officedocument.presentationml.presentation
    application/vnd.openxmlformats-officedocument.spreadsheetml.sheet application/vnd.openxmlformats-officedocument.wordprocessingml.document
  ]
  CONTENT_TYPES = {"documents" => DOCUMENTS, "videos" => VIDEOS}
  # Cloudflare lets no more through in one request.
  MOST_BYTES = 95.megabytes

  include PubliclyShown

  shown_as "sf"

  has_one_attached :file, service: PublicFile::STORE

  # What the block that it is sent from can show. Set it before the upload.
  attr_accessor :wanted

  validates :content_type, inclusion: {in: -> { it.wanted ? CONTENT_TYPES.fetch(it.wanted) : CONTENT_TYPES.values.flatten }, message: ->(*) { I18n.t "gestio.site_files.refusals.type" }}
  validates :byte_size, numericality: {less_than_or_equal_to: MOST_BYTES, message: ->(*) { I18n.t "gestio.site_files.refusals.size", megabytes: MOST_BYTES / 1.megabyte }}

  scope :latest, -> { order(created_at: :desc, id: :desc) }
  scope :videos, -> { where(content_type: VIDEOS) }
  scope :documents, -> { where.not(content_type: VIDEOS) }

  # The key is also in the row, so that a public page finds the address without reading the tables of
  # the files, whose changes purge no page.
  def upload=(upload)
    self.name = upload.original_filename
    self.byte_size = upload.size
    self.content_type = type_of(upload)
    self.key = ActiveStorage::Blob.generate_unique_secure_token + ::File.extname(name).downcase[/\A\.\w+\z/].to_s
    self.file = {key:, io: upload.tempfile, filename: name, content_type:, identify: false, metadata: {analyzed: true}} if valid?
  end

  # The name only makes more exact what the content says: which kind of Office file a zip is, or that a
  # film is an MP4. It does not count for content that says nothing.
  def type_of(upload)
    ::File.open(upload.path, "rb") do |file|
      inside = Marcel::MimeType.for(file)
      (inside == Marcel::MimeType::BINARY) ? inside : Marcel::MimeType.for(file, name: upload.original_filename)
    end
  end
  private :type_of

  def address = PublicFile.store.url(key)
  def ready? = ready_at.present?

  # PublicFile calls this when the copy is where visitors get it.
  def public_file_arrived = ready? || update!(ready_at: Time.current)
end
