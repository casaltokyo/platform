class Wix::OldText
  attr_reader :notes

  def initialize(data, old_addresses:)
    @data, @old_addresses = data, old_addresses
    @notes = []
  end

  def id = @data.fetch("id")
  def title = @data.fetch("title")
  def pair = nil
  def writer = nil
  def new_path = @old_addresses.new_path(old_path)

  def left_out = (:other_page if new_path && !new_path.start_with?("#{model.folder}/"))

  def rank = id

  def text_digest = digest(title, document)
  def settings_digest = digest(*settings_there)

  def counts = Wix::RichContent.counts(document)

  Gallery = Data.define(:name, :pictures)

  # What has to be here before the text is written.
  def galleries = in_document[:galleries].map { Gallery.new(name: title, pictures: it) }
  def pictures = [*in_document[:pictures], *cover_id]
  def files = in_document[:files]
  def year = nil

  def content(media)
    converted = Wix::RichContent.new(document, name: title, photos: media.photos, files: media.files, links: media.links)
    note({reason: :without_text, detail: title}) if converted.blocks.empty?
    {title:, blocks: converted.blocks}.tap { note(*converted.notes) }
  end

  def note(*notes) = @notes.concat(notes.map { it.to_h.stringify_keys.transform_values(&:to_s) })

  private

  def digest(*parts) = Digest::SHA256.hexdigest(parts.to_json)

  def in_document = @_in_document ||= Wix::RichContent.media_in(document)
  def cover_id = cover && Wix::RichContent.media_id(cover)
  def poster(media) = cover && media.poster(cover, name: title)
end
