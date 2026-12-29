# A piece of an edition. Each kind is a class in app/models/block, with a view for visitors in
# app/views/blocks and one for the editor in app/views/gestio/blocks. FIELDS are those that the editor
# sends, and setting keeps one in the settings of the row.
class Block < ApplicationRecord
  include PubliclyShown

  KINDS = %w[text picture gallery video file button list classes columns band activity_card announcement_card]
  OF_PAGES = KINDS - %w[activity_card announcement_card]
  LEAVES = OF_PAGES - %w[columns band]

  belongs_to :edition, inverse_of: :blocks

  # The fields that hold words, which a translation changes. All the others stay as they are.
  class_attribute :worded, default: []

  # The editor gives it one before the block is saved.
  validates :id, format: /\A\h{8}(-\h{4}){3}-\h{12}\z/, allow_nil: true

  # Here and not in Block::Text, so that all the blocks of a page are loaded together.
  has_rich_text :body

  # Such as #inscripcio. In a mail or beside a box of a form there is no page around the text.
  validate -> { errors.add :base, I18n.t("gestio.refusals.link_in_page") }, on: :publication, if: -> { !left_out? && !edition.owner.has_page? && links.any? { it.start_with? "#" } }

  before_save -> { raise ActiveRecord::ReadOnlyRecord, "What was published does not change" }, unless: -> { edition.draft? }

  class << self
    def of_kind(kind) = const_get(KINDS.fetch(KINDS.index(kind.to_s)).camelize, false)
    def kind = name.demodulize.underscore
    def new_id = SecureRandom.uuid_v7(extra_timestamp_bits: 12)

    # The names of the fields, also of one that holds a list.
    def field_names = self::FIELDS.flat_map { it.is_a?(Hash) ? it.keys : it }

    def holds = []

    # How many lists of them.
    def places = 0

    private

    def setting(*names, &tidy)
      tidy ||= -> { it.to_s.squish.presence }
      store_accessor :settings, *names
      names.each { |name| define_method(:"#{name}=") { |value| super(tidy.call(value)) } }
    end

    # Somebody who types www.example.com or an address of email means a link.
    def link_setting
      setting(:link) { tidy_link it.to_s.strip }
      define_method(:checked?) { true }
      define_method(:links) { [link].compact }
      validate -> { errors.add :link, I18n.t("gestio.refusals.link") }, on: :publication, if: -> { link && !left_out? && !SafeText.link?(link) }
    end

    def one_of(name, values)
      setting(name) { values.include?(it.to_s) ? it.to_s : values.first }
      define_method(name) { super() || values.first }
    end

    def tidy_link(link)
      return link.presence if SafeText.link?(link)

      case link
      when /\A[^@\s\/]+@[^@\s\/]+\.[^@\s\/]+\z/ then "mailto:#{link}"
      when %r{\A[[:alnum:]-]+(\.[[:alnum:]-]+)*\.[[:alpha:]]{2,}([/?#]\S*)?\z} then "https://#{link}"
      else link.presence
      end
    end
  end

  delegate :kind, to: :class

  # It changes only in a draft, which no page shows. Publishing purges the pages of the owner.
  def edge_tags = []

  def copy_to(edition, **) = dup.tap { it.assign_attributes edition:, ** }

  def words = settings.values.join(" ")

  # What two texts are compared by.
  def content = [kind, hidden, column, self.class.field_names.excluding(:body).to_h { [it, public_send(it)] }.compact_blank, body.body&.to_html.presence]

  def texts = worded.index_with { public_send it }.compact_blank

  # As Edition#write takes it, without what is inside. words are the new ones, by the names of texts.
  def with_words(words) = {kind:, hidden:, **self.class.field_names.index_with { public_send it }, **words}

  def parent = parent_id && edition&.blocks&.find { it.id == parent_id }

  # The blocks inside. The columns are counted from 0, and a band has one.
  def inside(column = 0) = edition.blocks_in(id, column)
  def shown_inside(column = 0) = inside(column).select(&:shown?)

  def held_and_shown = []

  # Whether publishing can find something missing in it.
  def checked? = false

  def links = []

  # Visitors do not get an empty place.
  def shown? = !hidden && !nothing_to_show?
  def nothing_to_show? = false
  def waits_for_part? = false

  # Hidden, or in something that does not show it. Then it may be unfinished.
  def left_out? = hidden || !!parent&.leaves_out?(self)
  def leaves_out?(_block) = left_out?

  # Those that exist, in order. A page leaves out one that is not ready.
  def photo_ids = []
  def photos = photo_ids.filter_map { edition.photos[it] }
  def ready_photos = photos.select(&:ready?)

  # What somebody can appear in, as PhotoCheck takes it. Also a photo that is held back, which the text shows as soon
  # as it is released.
  def photographed = Photo.with_web_versions.kept(photo_ids).to_a

  def activity_id = nil
  def announcement_id = nil
  def site_file_id = nil
  def site_file = edition.site_files[site_file_id]
end
