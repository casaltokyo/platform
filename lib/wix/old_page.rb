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
# of its pages, instead of photos. The photos go into the album of that name, or into one with the title.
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

  # Also those inside others.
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
  def files = media_ids(blocks.pluck("file").compact)

  def content(media) = {title:, blocks: document.map { block it, media }}

  private

  def document = FirstContent.in_language(@data.fetch("blocks"), language)
  def settings_there = []
  def blocks = document.flat_map { |block| [].tap { |all| self.class.each_block([block]) { all << it } } }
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
