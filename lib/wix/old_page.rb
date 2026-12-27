# A page of the old site in one language. Its editor cannot give a page as a text, so somebody has written
# it in a file, as config/first_content.yml has the home page:
#
#   address: /qui-som
#   title: {ca: Qui som, ja: 私たちについて}
#   blocks:
#     - {kind: picture, photo: abc~mv2.jpg}
#     - {kind: text, body: {ca: "<p>Hola</p>", ja: "<p>こんにちは</p>"}}
#
# photo, photos and file are identifiers of the old site.
class Wix::OldPage < Wix::OldText
  def self.all_in(file, old_addresses:)
    page = YAML.safe_load_file(file)
    Edition::LANGUAGES.select { page.fetch("title").key? it }.map { |language| new(page.merge("language" => language), old_addresses:) }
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

  def content(media) = {title:, blocks: document.map { block it, media }}

  private

  def document = FirstContent.in_language(@data.fetch("blocks"), language)
  def settings_there = []

  def block(fields, media)
    fields = fields.symbolize_keys
    fields[:photo_id] = media.photo(fields.delete(:photo), name: title) if fields.key? :photo
    fields[:photo_ids] = fields.delete(:photos).map { media.photo it, name: title } if fields.key? :photos
    fields[:site_file_id] = media.file(fields.delete(:file), name: title) if fields.key? :file
    fields[:columns] = fields[:columns].map { |column| column.map { block it, media } } if fields.key? :columns
    fields
  end
end
