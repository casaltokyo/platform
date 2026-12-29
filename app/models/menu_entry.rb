# An entry of the menu, or a link of the footer. It leads to an address of the site or to another site.
class MenuEntry < ApplicationRecord
  include PubliclyShown

  shown_on_every_page

  belongs_to :parent, class_name: "MenuEntry", optional: true
  has_many :entries, -> { in_order }, class_name: "MenuEntry", foreign_key: :parent_id, dependent: :destroy, inverse_of: :parent
  has_many :shown_entries, -> { shown.in_order }, class_name: "MenuEntry", foreign_key: :parent_id

  NETWORKS = {"facebook.com" => "facebook", "instagram.com" => "instagram", "twitter.com" => "x", "x.com" => "x"}

  # The footer has three places: next to the name of the Casal, the line below, and the social networks.
  enum :area, %w[menu footer legal social].index_by(&:itself)

  normalizes :name_ca, :name_ja, with: -> { it.squish }
  normalizes :link, with: -> { as_an_address(it.strip).presence }

  validates :name_ca, :name_ja, presence: true, length: {maximum: 60}
  validates :link, format: %r{\A(/(?!/)[^?#\s]*|https?://\S+|mailto:\S+|tel:\S+)\z}, allow_nil: true
  validate :one_level_below, if: :parent

  # A short address, or one that the page had, would show the entry without its link.
  before_validation -> { self.link = Address.find_by(path: link)&.owner&.path || link }, if: -> { link_changed? && of_site? }
  before_validation -> { self.position ||= (siblings.maximum(:position) || 0) + 1 }
  # Kept here, so that a page asks only for the menu, and a change of one page leaves the others stored.
  before_save -> { self.reachable_from = page&.visible_from }
  # The page of a post with a date appears by itself, and its link too.
  after_save -> { EdgePurge.ask_at reachable_from, purge_tags }, if: -> { saved_change_to_reachable_from? && reachable_from&.future? }

  scope :in_order, -> { order(:position, :id) }
  scope :at_the_top, -> { where(parent_id: nil) }
  scope :shown, -> { where(hidden_at: nil) }

  class << self
    def refresh(path) = where(link: path).find_each(&:save!)

    def as_an_address(link)
      link = Address.catalan(link)
      Address.of_site?(link) ? Address.normalize_value_for(:path, link) : link
    end

    def repoint(old, new) = where(link: old).find_each { it.update! link: new }
  end

  def name(locale = I18n.locale) = {ca: name_ca, ja: name_ja}.fetch(locale.to_sym)

  def network = NETWORKS[link.to_s[%r{\Ahttps?://(?:www\.)?([^/]+)}, 1]]

  # What opens below it. Its own page comes first, because its name only opens the list.
  def list = link ? [self, *shown_entries] : shown_entries

  def of_site? = link.to_s.start_with?("/")

  def leads_somewhere? = link.present? && (!of_site? || reachable_page? || Address.of_application?(link))

  def move(direction)
    transaction do
      in_order = siblings.in_order.to_a
      place = in_order.index(self)
      other = (direction == "up") ? place - 1 : place + 1
      next unless other.between?(0, in_order.size - 1)

      in_order[place], in_order[other] = in_order[other], in_order[place]
      in_order.each.with_index(1) { |entry, position| entry.update!(position:) unless entry.position == position }
    end
  end

  private

  def siblings = MenuEntry.where(area:, parent_id:)
  def reachable_page? = reachable_from.present? && !reachable_from.future? && kind_on_site?
  # By the address, so that a page does not ask for the record of every entry.
  def kind_on_site? = link.start_with?("#{Activity.folder}/") ? Activity.on_site? : Part.on?(:public_site)
  def page = (Address.current.find_by(path: link)&.owner if of_site?)

  def one_level_below
    errors.add :parent, :invalid if parent.parent_id || entries.any? || !menu? || !parent.menu?
  end
end
