# One text of a record in one language: a list of blocks under a title. The owner includes Editioned.
#
# It is written as a draft. Publishing makes it live and archives the one before. What was published
# never changes again, so an archived edition still says what somebody read.
class Edition < ApplicationRecord
  include PhotoChecks
  include PubliclyShown
  include InGoogleCalendars

  class Conflict < StandardError
    attr_reader :edition

    def initialize(edition)
      @edition = edition
      super("The text has changed since it was opened")
    end
  end

  LANGUAGES = I18n.available_locales.map(&:to_s)
  LONGEST_TITLE = 200
  LONGEST_OPENING = 400
  SENTENCE = /.+?(?:[.!?…]+(?=\s|\z)|[。！？]+|\z)/
  GAP = /[\[［]([^\]］]+)[\]］]/

  belongs_to :owner, polymorphic: true
  # The one that this was translated from, and the version of it that was read.
  belongs_to :source, class_name: "Edition", optional: true
  belongs_to :saved_by, class_name: "Member", optional: true
  belongs_to :published_by, class_name: "Member", optional: true
  has_many :translations, class_name: "Edition", foreign_key: :source_id, dependent: :nullify, inverse_of: :source
  has_many :blocks, -> { order(:position) }, dependent: :destroy, inverse_of: :edition, autosave: false

  enum :state, %w[draft live archived].index_by(&:itself), default: "draft"

  scope :published, -> { where.not(published_at: nil) }

  normalizes :title, with: -> { it.lines.map(&:squish).reject(&:empty?).join("\n").presence }

  validates :language, inclusion: LANGUAGES
  validates :title, length: {maximum: LONGEST_TITLE}
  # A draft may be half written.
  validates :title, presence: true, on: :publication
  validate -> { errors.add :base, :gaps if owner.gaps(self).any? }, on: :publication, if: :owner
  validate -> { errors.add :base, :no_text if owner.needs_words? && shown_blocks.all? { it.words.blank? } }, on: :publication, if: :owner

  before_save -> { raise ActiveRecord::ReadOnlyRecord, "What was published does not change" }, if: -> { state_in_database.in?(%w[live archived]) && (title_changed? || version_changed?) }
  after_save :owner_shows_another, if: -> { saved_change_to_state? || previously_new_record? }, unless: :draft?

  # The page also carries the tag of the owner. A draft is on no page, and is saved every few seconds.
  def edge_tags = (draft? || !(owner_type.constantize < PubliclyShown)) ? [] : [owner_type.constantize.edge_tag_of(owner_id)]

  def self.unsaved(blocks:, **) = new(**).showing(blocks)

  def showing(contents) = tap { association(:blocks).target = arrange(contents) }

  # What the editor sends back to say which text it was opened with.
  def mark = [id, state, version].join("-")
  def self.id_in(mark) = mark[/\A(.+)-[a-z]+-\d+\z/, 1]

  # What was read by somebody who translates it. Publishing does not change it.
  def reading = [id, version].join("-")

  # By a member, and not by an import, whose drafts nobody has touched.
  def being_written? = draft? && saved_by_id.present?

  def saved_by_attempt?(attempt) = draft? && attempt.present? && save_attempt == attempt

  # On one line. The title of the home page has two.
  def name = title&.squish

  # Blocks as the editor sends them, in order: {id:, kind:, hidden:, and the fields of that kind}. One
  # that holds others has them in columns:, a list for each. Those that are missing are deleted.
  def write(title:, blocks:, by:, save_attempt: nil)
    raise ArgumentError, "Only a draft can be written" unless draft?

    transaction do
      load_texts
      assign_attributes(title:)
      written = arrange(blocks)
      gone = self.blocks.reject { it.in? written }
      self.version += 1 if new_record? || changed? || gone.any? || written.any?(&:changed_for_autosave?)
      assign_attributes(saved_by: by, save_attempt:) if version_changed?
      save!
      gone.each(&:destroy!)
      written.each(&:save!)
      self.blocks.reset
      @_activities = @_announcements = @_photos = @_site_files = nil
    end
  end

  def says?(title:, blocks:)
    load_texts
    other = Edition.unsaved(owner:, language:, title:, blocks:)
    other.title == self.title && outline(other.blocks) == outline(self.blocks)
  end

  # The words that a translation changes, each by a name that says where it is.
  def texts
    load_texts
    {"title" => title, **blocks.flat_map { |block| block.texts.map { |field, text| [text_name(block, field), text] } }.to_h}.compact_blank
  end

  # What write takes to have this same text with other words. They come by the names that texts gives.
  def contents_with(words) = {title: words["title"], blocks: blocks_with(words)}

  # Those of the page itself, or of one column of another block.
  def blocks_in(parent_id = nil, column = nil) = blocks.select { it.parent_id == parent_id && it.column == column }

  # Of all the blocks at once, by identifier. A page is purged when one of them changes.
  def photos = @_photos ||= blocks.flat_map(&:photo_ids).uniq.then { it.any? ? Photo.listed.with_web_versions.chosen(it).index_by(&:id) : {} }
  def activities = @_activities ||= Activity.includes(:current_address, :live_editions, :venue).where(id: blocks.filter_map(&:activity_id).uniq).index_by(&:id)
  def announcements = @_announcements ||= Announcement.includes(:live_editions).where(id: blocks.filter_map(&:announcement_id).uniq).index_by(&:id)
  def site_files = @_site_files ||= SiteFile.where(id: blocks.filter_map(&:site_file_id).uniq).index_by(&:id)

  def shown_blocks = blocks_in.select(&:shown?).flat_map { [it, *it.held_and_shown] }

  # Of a sentence, which has only text blocks.
  def html = shown_blocks.map(&:html).join.html_safe

  # The first words of the page, for search engines and social networks.
  def summary = first_words&.truncate(160, separator: " ")

  def first_words
    load_texts
    shown_blocks.grep(Block::Text).lazy.filter_map { it.words.presence }.first
  end

  def first_sentences(count)
    load_texts
    text = shown_blocks.grep(Block::Text).lazy.filter_map(&:first_paragraph).first
    text.to_s.scan(SENTENCE).first(count).join.strip.truncate(LONGEST_OPENING, separator: " ").presence
  end

  def words
    load_texts
    [title, *shown_blocks.map(&:words)].compact.join(" ").squish
  end

  # Also those that wait for a part to be switched on: they show later without anybody publishing them again.
  def words_to_approve
    load_texts
    [title, *blocks.reject(&:left_out?).map(&:words)].compact.join(" ").squish
  end

  def in_brackets = words_to_approve.scan(GAP).flatten.map(&:squish).uniq

  # Of all the blocks at once.
  def load_texts = ActiveRecord::Associations::Preloader.new(records: blocks.to_a, associations: :rich_text_body).call

  def publish(by:)
    return false unless ready_to_publish? && people_looked_for?(by)
    # Nothing was changed, and going live again would only move its date.
    return true if live?

    go_live(published_by: by)
    true
  end

  # The title and every block, so that all that is missing is said at once.
  def ready_to_publish? = [self, *blocks].map { it.valid? :publication }.all?

  def publishable_so_far? = [self, *blocks].none? { it.errors.any? }

  # Brings back an earlier one, unless what it shows has changed so that it could not be published today.
  # The draft, if there is one, stays as it is.
  def publish_again(by:)
    raise ArgumentError, "It was never published" unless archived?
    return false unless ready_to_publish? && people_looked_for?(by)

    go_live(published_by: by)
    true
  end

  # Also when the text that it came from is gone.
  def translation? = source_version.present?

  def withdraw = update!(state: "archived")

  # Gives up a draft. A translation of it goes back to the text that stays, and is behind that one.
  def discard
    raise ArgumentError, "Only a draft can be given up" unless draft?

    transaction do
      stays = owner.live_edition(language)
      translations.each { it.update! source: stays, source_version: 0 } if stays
      translations.reset
      destroy!
    end
  end

  # A draft with the same content, not saved. Its blocks have identifiers already, so that the editor
  # can send them back.
  def copy(**)
    load_texts
    Edition.new(owner:, language:, title:, source:, source_version:, **).tap do |copy|
      ids = blocks.to_h { [it.id, Block.new_id] }
      blocks.each { it.copy_to copy, id: ids[it.id], parent_id: ids[it.parent_id] }
    end
  end

  def copy_to_translate(language) = copy(language:, source: self, source_version: version)

  # The text it was translated from is another by now. The draft counts too: whoever is translating
  # sees both.
  def outdated?
    return false unless source_id

    newest = owner.newest_edition(source.language)
    newest.present? && [newest.id, newest.version] != [source_id, source_version]
  end

  # Nothing changes when the source is not the one that was read any more, or is gone.
  def confirm_translation(reading)
    newest = source && owner.newest_edition(source.language)
    return false unless newest&.reading == reading

    update! source: newest, source_version: newest.version
  end

  protected

  # The blocks with what was sent, not saved: each one before those that it holds.
  def arrange(contents)
    place(contents).each_with_index { |block, position| block.position = position }
  end

  private

  # A draft is saved every few seconds, and a calendar has only the title.
  def changes_calendars? = owner_type == "Activity" && (destroyed? || saved_change_to_title? || saved_change_to_state?)

  def text_name(block, field) = [block.kind, block.position, field].join("_")

  def blocks_with(words, parent_id = nil, column = nil)
    blocks_in(parent_id, column).map do |block|
      own = block.texts.to_h { |field, _| [field, words.fetch(text_name(block, field))] }
      {**block.with_words(own), columns: Array.new(block.class.places) { blocks_with words, block.id, it }}
    end
  end

  def place(contents, parent: nil, column: nil)
    contents.flat_map do |fields|
      block = block_for(fields)
      raise ArgumentError, "A #{parent&.kind || owner_type} does not hold a #{block.kind}" unless block.kind.in?(parent ? parent.class.holds : owner.block_kinds)

      columns = fields.fetch(:columns, [])
      # The editor would not show the others, and the next save would delete what is in them.
      raise ArgumentError, "A #{block.kind} has #{block.class.places} columns" if columns.size > block.class.places

      block.assign_attributes(**fields.except(:id, :kind, :columns), parent_id: parent&.id, column:)
      [block, *columns.each_with_index.flat_map { |inside, number| place(inside, parent: block, column: number) }]
    end
  end

  def block_for(fields)
    (fields[:id] && blocks.find { it.id == fields[:id] }) || Block.of_kind(fields[:kind]).new(id: fields[:id] || Block.new_id, edition: self)
  end

  def outline(blocks)
    places = blocks.each_with_index.to_h { |block, place| [block.id, place] }
    blocks.map { [places[it.parent_id], *it.content] }
  end

  def go_live(published_by:)
    transaction do
      # Without callbacks: between the two, the menu would see a page that is not there, and purge every
      # page of the site. The one that goes live purges what showed the one before.
      owner.editions.live.where(language:).excluding(self).update_all state: "archived", updated_at: Time.current
      update!(state: "live", published_at: Time.current, published_by:)
      owner.edition_published
    end
  end

  def owner_shows_another
    EdgePurge.ask owner.purge_tags if owner.is_a? PubliclyShown
    owner.follow_in_menu if owner.is_a? Addressed
  end
end
