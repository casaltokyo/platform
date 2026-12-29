# A page of the old site in one language. Its editor cannot give a page as a text, so somebody has written
# it in a file, as config/first_content.yml has the home page:
#
#   address: /qui-som
#   title: {ca: Qui som, ja: 私たちについて}
#   blocks:
#     - {kind: picture, photo: abc~mv2.jpg}
#     - {kind: text, body: {ca: "<p>Hola</p>", ja: "<p>こんにちは</p>"}}
#     - {kind: gallery, layout: whole, album: Calçotada 2024, gallery: 3f0c…}
#
# photo, photos and file are identifiers of files of the old site, and gallery is that of a gallery of one
# of its pages, instead of photos. Those of photos or gallery go into an album with that name, or with the
# title of the page.
class Wix::OldPage < Wix::OldText
  def self.all_in(file, old_addresses:, pictures_of:)
    page = YAML.safe_load_file(file)
    each_block(page.fetch("blocks")) { |block| block["photos"] = pictures_of.call(block.delete("gallery")) if block.key? "gallery" }
    languages = languages_in(page.values_at("title", "blocks")).uniq
    raise ArgumentError, "#{file.basename} says no language" if languages.empty?

    languages.map { |language| new(page.merge("language" => language), old_addresses:) }
  end

  # Those of the blocks count too, so that a page whose title lacks one stops. What is no block is a
  # text in several languages.
  def self.languages_in(content)
    case content
    when Array then content.flat_map { languages_in it }
    when Hash then content.key?("kind") ? languages_in(content.values) : content.assert_valid_keys(*Edition::LANGUAGES).keys
    else []
    end
  end
  private_class_method :languages_in

  def self.each_block(blocks, &)
    blocks.each do |block|
      yield block
      block.fetch("columns", []).each { each_block(it, &) }
    end
  end

  def model = Page
  def id = "#{language} #{new_path}"
  def language = @data["language"]
  def title = @data["title"].fetch(language)
  def new_path = @data.fetch("address")
  def old_path = nil
  def left_out = nil
  def settings(*, **) = {}
  def counts = {}
  def galleries = blocks.select { it.key? "photos" }.map { Gallery.new(name: it["album"] || title, pictures: media_ids(it["photos"])) }
  def pictures = media_ids(blocks.pluck("photo").compact)
  def videos = files_of("video")
  def documents = files_of("file")

  def content(media)
    note(*notes_about_gone)
    {title:, blocks: document.map { block it, media }}
  end

  private

  def notes_about_gone
    missing = self.class.to_enum(:each_block, whole_document).sum { |block| media_ids([*block.values_at("photo", "file").compact, *block["photos"]]).count { @gone.include? it } }
    missing.zero? ? [] : [{reason: :files_gone, detail: missing}]
  end

  def whole_document = FirstContent.in_language(@data.fetch("blocks"), language)
  def document = @_document ||= without_gone(whole_document)
  def whole_cover = nil

  def without_gone(blocks)
    return blocks if @gone.empty?

    blocks.filter_map do |block|
      lost = block.slice("photo", "file").compact.select { |_, old| @gone.include? Wix::RichContent.media_id(old) }.keys
      # Without its picture a band still has what it holds.
      next if lost.any? && block["kind"] != "band"

      photos = block["photos"]&.reject { @gone.include? Wix::RichContent.media_id(it) }
      block.except(*lost).merge({"photos" => photos, "columns" => block["columns"]&.map { without_gone it }}.compact) unless block["photos"].present? && photos.empty?
    end
  end

  def settings_there = []
  def blocks = self.class.to_enum(:each_block, document).to_a
  def files_of(kind) = media_ids(blocks.select { it["kind"] == kind }.pluck("file").compact)
  def media_ids(old) = old.map { Wix::RichContent.media_id it }

  def block(fields, media)
    fields = fields.symbolize_keys.except(:album)
    fields[:photo_id] = media.photo(fields.delete(:photo), name: title) if fields.key? :photo
    fields[:photo_ids] = fields.delete(:photos).map { media.photo it, name: title } if fields.key? :photos
    fields[:site_file_id] = media.file(fields.delete(:file), name: title) if fields.key? :file
    fields[:columns] = fields[:columns].map { |column| column.map { block it, media } } if fields.key? :columns
    fields
  end
end
