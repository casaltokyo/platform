# One size of a photo, for visitors. It keeps nothing of what the camera wrote in the file, such as the
# position, except the colour profile.
class Photo::WebVersion < ApplicationRecord
  # The widest each one gets, in pixels. A phone or a good screen needs about twice the width that the
  # page gives to the picture.
  WIDTHS = {
    thumbnail: 400, # Four in a row, in a gallery and in the workspace.
    medium: 800,    # Three in a row, as the posters, or the width of a phone.
    large: 1480,    # The column of a post, or the whole page on an ordinary screen.
    full: 2280      # The whole page on a good screen, and a picture opened by itself.
  }
  # What Facebook, X and LINE show next to a link. Not all of them read WebP.
  SOCIAL = [1200, 630]
  # A long picture stops here, because WebP ends at 16,383 pixels.
  MOST_TIMES_AS_TALL = 3

  include PubliclyShown

  belongs_to :photo
  has_one_attached :file, service: StoredFile::PUBLIC, dependent: false

  enum :name, [*WIDTHS.keys, :social].index_with(&:to_s)

  scope :waiting, -> { where(waiting: true) }

  class << self
    # They wait until replace_all, so that a photo that is on a page already does not go away meanwhile.
    def make_all(photo, path, mark: nil)
      waiting.where(photo:).destroy_all
      whole = in_memory(shrink(path, WIDTHS[:full]))

      WIDTHS.each do |name, width|
        picture = (width < whole.width || whole.height > width * MOST_TIMES_AS_TALL) ? whole.thumbnail_image(width, height: width * MOST_TIMES_AS_TALL, size: :down) : whole
        marked = mark ? mark.put_on(picture) : picture
        keep photo, name, marked, ".webp", marked.webpsave_buffer(Q: 80, keep: :icc)
        break if picture.equal? whole
      end

      social = for_social_networks(whole).then { mark ? mark.put_on(it) : it }
      keep photo, :social, social, ".jpg", social.jpegsave_buffer(Q: 82, keep: :icc, interlace: true)
    end

    # The address of the one for social networks is in mails and in links that people shared, and it goes on
    # leading to the picture.
    def replace_all(photo)
      made, before = where(photo:).partition(&:waiting)
      former = before.find(&:social?)
      before.each(&:destroy!)
      made.each { it.update! waiting: false, former_keys: (it.social? && former) ? [*former.former_keys, former.key] : [] }
    end

    # Anybody can ask for any address, and only those of social networks are kept.
    def with_former_key(key) = (social.find_by("EXISTS (SELECT 1 FROM json_each(former_keys) WHERE value = ?)", key) if key.to_s.end_with?(".jpg"))

    private

    # Upright, and in the colours of a screen when the file has those of a printer.
    def shrink(path, width) = Vips::Image.thumbnail(path, width, height: width * MOST_TIMES_AS_TALL, size: :down, fail_on: :truncated)

    # Not copy_memory, which does not look whether libvips could read the file: when it could not, the next use
    # of the picture ends the whole process.
    def in_memory(picture)
      copy = Vips.vips_image_copy_memory(picture)
      raise Vips::Error if copy.null?
      Vips::Image.new(copy)
    end

    # A wide picture fills the frame. A poster stands whole on white, because a cut would take its text.
    def for_social_networks(picture)
      width, height = SOCIAL
      picture = picture.flatten(background: 255) if picture.has_alpha?
      return picture.thumbnail_image(width, height:, crop: :centre) if picture.width >= picture.height * 4 / 3.0

      picture.thumbnail_image(width, height:, size: :down).gravity(:centre, width, height, extend: :white)
    end

    # The key is also in the row, so that a public page finds the address without reading the tables of
    # the files, whose changes purge no page.
    def keep(photo, name, picture, ending, content)
      key = ActiveStorage::Blob.generate_unique_secure_token + ending
      create! photo:, name:, key:, waiting: true, width: picture.width, height: picture.height,
        file: {key:, io: StringIO.new(content), filename: "#{name}#{ending}", content_type: Mime[ending.delete(".")].to_s, identify: false, metadata: {analyzed: true}}
    end
  end

  def address = StoredFile.address_of(key)

  def edge_tags = [Photo.edge_tag_of(photo_id)]
end
