class Fake::WixGateway < WixGateway
  include Fake::Recorder

  def self.text(*paragraphs) = {"nodes" => paragraphs.map { {"type" => "PARAGRAPH", "nodes" => [{"type" => "TEXT", "textData" => {"text" => it, "decorations" => []}}]} }}

  def self.picture(id) = {"type" => "IMAGE", "nodes" => [], "imageData" => {"image" => {"src" => {"id" => id}, "width" => 1200, "height" => 800}}}
  def self.gallery(*ids) = {"type" => "GALLERY", "nodes" => [], "galleryData" => {"items" => ids.map { {"image" => {"media" => {"src" => {"url" => "https://static.wixstatic.com/media/#{it}"}, "width" => 1200, "height" => 800}}} }, "options" => {"layout" => {"type" => "GRID"}}}}

  PICTURES = %w[invented-1~mv2.jpg invented-2~mv2.jpg invented-3~mv2.jpg invented-4~mv2.jpg]
  POSTS = [
    {"id" => "invented-post-1", "title" => "Sortida al mont Prova", "language" => "ca", "translationId" => "invented-pair", "firstPublishedDate" => "2021-05-02T01:00:00Z", "url" => {"path" => "/single-post/invented-1"}, "richContent" => {"nodes" => [*text("Vam pujar al mont Prova.")["nodes"], picture(PICTURES[0])]}},
    {"id" => "invented-post-2", "title" => "プルーバ山への遠足", "language" => "ja", "translationId" => "invented-pair", "firstPublishedDate" => "2021-05-03T01:00:00Z", "url" => {"path" => "/single-post/invented-2"}, "richContent" => text("プルーバ山に登りました。")},
    {"id" => "invented-post-3", "title" => "Tarda de jocs", "language" => "ca", "firstPublishedDate" => "2022-03-06T01:00:00Z", "url" => {"path" => "/single-post/invented-3"}, "richContent" => {"nodes" => [*text("Vam jugar tota la tarda.")["nodes"], gallery(*PICTURES[1, 2])]}}
  ]
  EVENTS = [
    {"id" => "invented-event-1", "title" => "Sopar de prova", "slug" => "invented-event-1", "status" => "ENDED", "createdDate" => "2021-10-01T01:00:00Z", "updatedDate" => "2021-12-05T01:00:00Z",
     "dateAndTimeSettings" => {"startDate" => "2021-12-04T09:00:00Z", "endDate" => "2021-12-04T12:00:00Z"}, "registration" => {"type" => "TICKETING", "tickets" => {"highestPrice" => {"value" => "5000"}}}, "description" => text("Un sopar per a tothom.")}
  ]

  FOLDERS = [{"id" => "invented-folder", "displayName" => "Festes", "parentFolderId" => ROOT_FOLDER}, {"id" => "invented-inner", "displayName" => "2022", "parentFolderId" => "invented-folder"}]
  GALLERIES = {"invented-gallery" => PICTURES.last(1)}

  # A picture of one colour, which its name decides.
  def self.drawn(id)
    colour = Digest::SHA256.digest(id).bytes.first(3)
    Vips::Image.black(1200, 800, bands: 3).draw_rect(colour, 0, 0, 1200, 800, fill: true).copy(interpretation: :srgb).jpegsave_buffer
  end

  # The originals by their identifiers.
  def self.originals = @_originals ||= PICTURES.to_h { [it, drawn(it)] }

  def self.originals=(contents)
    @_originals = contents
  end

  def self.kind_of(id) = {".pdf" => "DOCUMENT", ".jpg" => "IMAGE", ".png" => "IMAGE", ".gif" => "IMAGE"}.fetch(File.extname(id), "VIDEO")

  # What the list says of a file, whatever its original is.
  def self.described(id, content, **more)
    url = (kind_of(id) == "DOCUMENT") ? "https://site.usrfiles.com/ugd/#{id}" : "https://static.wixstatic.com/media/#{id}"
    {"id" => id, "displayName" => "Foto #{id}", "url" => url, "mediaType" => kind_of(id), "sizeInBytes" => content.bytesize.to_s, "parentFolderId" => "invented-inner", "state" => "OK", **more.stringify_keys}
  end

  class_attribute :old_posts, default: POSTS
  class_attribute :old_events, default: EVENTS
  class_attribute :old_folders, default: FOLDERS
  class_attribute :old_galleries, default: GALLERIES
  # Nil lists the originals as they are.
  class_attribute :old_files
  class_attribute :totals, default: {}

  def self.reset
    super
    self.old_posts, self.old_events, self.totals = POSTS, EVENTS, {}
    self.old_folders, self.old_galleries, self.old_files, @_originals = FOLDERS, GALLERIES, nil, nil
  end

  def original(kind, id, file)
    record(:original, kind:, id:)
    file.write self.class.originals.fetch(id)
  end

  private

  def page_of_files(cursor)
    all = old_files || self.class.originals.map { |id, content| self.class.described(id, content) }
    [page(:files, all, FILES_AT_ONCE, cursor.to_i), next_after(cursor, all)]
  end

  def page_of_folders(parent, cursor)
    all = old_folders.select { it["parentFolderId"] == parent }
    [page(:folders, all, FILES_AT_ONCE, cursor.to_i), next_after(cursor, all)]
  end

  def page_of_gallery(id, limit, offset)
    page(:gallery, old_galleries.fetch(id).map { {"type" => "IMAGE", "image" => {"imageInfo" => {"id" => it}}} }, limit, offset)
  end

  def next_after(cursor, all) = (cursor.to_i + FILES_AT_ONCE).then { it.to_s if it < all.size }

  def page_of_posts(limit, offset) = page(:posts, old_posts, limit, offset)
  def page_of_events(limit, offset) = page(:events, old_events, limit, offset)

  def page(name, all, limit, offset)
    record(name, limit:, offset:)
    List.new(items: all.drop(offset).first(limit), total: totals.fetch(name, all.size))
  end
end
