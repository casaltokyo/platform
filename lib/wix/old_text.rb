class Wix::OldText
  attr_reader :notes

  def initialize(data, old_addresses:)
    @data, @old_addresses = data, old_addresses
    @notes, @gone = [], Set.new
  end

  # What it shows that nobody can give any more, not even the old site.
  def leave_out(gone)
    @gone = gone & shown
    @_document = @_in_document = nil
  end

  def shown = kinds_shown.keys

  # Each file with the kind by which the old site gives it.
  def kinds_shown
    {"IMAGE" => [*pictures, *galleries.flat_map(&:pictures)], "VIDEO" => videos, "DOCUMENT" => documents}.flat_map { |kind, ids| ids.map { [it, kind] } }.to_h
  end

  def id = @data.fetch("id")
  def title = @data.fetch("title")
  def pair = nil
  def writer = nil
  def new_path = @old_addresses.new_path(old_path)

  def left_out = (:other_page if new_path && !new_path.start_with?("#{model.folder}/"))

  def rank = id

  # What is said about a lost picture changes too when the text that is left does not.
  def text_digest = digest(title, document, *notes_about_gone)
  def settings_digest = digest(*settings_there)

  def counts = Wix::RichContent.counts(document)

  Gallery = Data.define(:name, :pictures)

  # What has to be here before the text is written.
  def galleries = in_document[:galleries].map { Gallery.new(name: title, pictures: it) }
  def pictures = [*in_document[:pictures], *cover_id]
  def videos = in_document[:videos]
  def documents = in_document[:documents]
  def files = [*videos, *documents]
  def year = nil

  def content(media)
    converted = Wix::RichContent.new(document, name: title, photos: media.photos, files: media.files, links: media.links)
    note({reason: :without_text, detail: title}) if converted.blocks.empty?
    {title:, blocks: converted.blocks}.tap { note(*converted.notes, *notes_about_gone) }
  end

  def note(*notes) = @notes.concat(notes.map { it.to_h.stringify_keys.transform_values(&:to_s) })

  private

  def digest(*parts) = Digest::SHA256.hexdigest(parts.to_json)

  # Subclasses say what it is with everything, and which picture is its cover.
  def document = @_document ||= Wix::RichContent.without(@gone, whole_document)
  def cover = (whole_cover unless cover_gone?)
  def cover_gone? = !!whole_cover && @gone.include?(Wix::RichContent.media_id(whole_cover))

  def notes_about_gone
    missing = Wix::RichContent.media_in(whole_document).values.flatten.count { @gone.include? it }
    return [] if missing.zero?

    [{reason: :files_gone, detail: missing}, *Wix::RichContent.words_with(@gone, whole_document).map { {reason: :words_of_picture, detail: it} }]
  end

  def in_document = @_in_document ||= Wix::RichContent.media_in(document)
  def cover_id = cover && Wix::RichContent.media_id(cover)

  def poster(media)
    note({reason: :cover_gone, detail: title}) if cover_gone?
    cover && media.photo(cover, name: title)
  end
end
