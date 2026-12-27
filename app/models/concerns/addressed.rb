# A record with a page at an address that people can read. It also includes Editioned and
# PubliclyShown, and says with shown_since from which moment visitors may see it. Its
# table has hidden_at.
#
# A record with a route of its own, such as /blog/:slug, names the action that answers there and what
# comes before its own word: shown_by "public/posts#show", under: "/blog". The others are at any free
# address.
module Addressed
  extend ActiveSupport::Concern

  # The route that takes every address that is left.
  GENERAL = "public/pages#show"

  included do
    has_many :addresses, as: :owner, dependent: :destroy
    has_one :current_address, -> { current }, as: :owner, class_name: "Address"

    class_attribute :shown_at, default: GENERAL
    class_attribute :folder, default: ""
    # For a title without Latin letters.
    class_attribute :untitled_address, default: "pagina"

    validates :hidden_at, absence: {message: ->(record, _) { record.why_needed }}, if: :needed?

    before_destroy :stay_in_menu, prepend: true
    before_destroy :stay_if_needed, prepend: true
    after_save :follow_in_menu
  end

  class_methods do
    def shown_by(action, under:)
      self.shown_at = action
      self.folder = under
    end

    # Whether visitors can open the pages of this kind at all.
    def on_site? = Part.on?(:public_site)
  end

  # The Catalan path. LanguageHelper#address_in gives it in another language.
  def path = current_address&.path

  # Nil while it is hidden or nothing is published.
  def visible_from = (shown_since if hidden_at.nil? && live_editions.any?)

  def home? = false

  # A kind of record can have some without a page. They have no address either.
  def has_page? = true

  # Whether visitors read its text somewhere, which can be a form or a mail.
  def publishable? = has_page?

  # Whether the site or the program counts on it. Then it stays at its address, and nobody hides or
  # deletes it.
  def needed? = false
  def why_needed = I18n.t("gestio.refusals.needed.#{model_name.param_key}", locale: :ca)

  # Whether the editor shows its address and what can be done with it.
  def settings? = true

  # What visitors can do below the text: a partial, or nil.
  def below_text = nil

  # The photo that stands for it in a list or in a social network, if somebody chose one.
  def picture = nil

  def visible? = visible_from.present? && !visible_from.future?

  def suggested_path
    Address.numbered("#{folder}/#{address_word}").find(-> { raise "No free address like #{address_word}" }) { Address.new(path: it, kind: "current", owner: self).valid? }
  end

  def give_address = has_page? && move_to(suggested_path)

  # The old address leads here from now on. False, with an error, when the new one is not free. One
  # that only leads to another record is free with take: true, and then no longer leads there.
  def move_to(new_path, take: false)
    return refuse(path, :needed) if needed? && path && Address.normalize_value_for(:path, new_path) != path

    claim Address.new(path: new_path, kind: "current", owner: self), take: do |address|
      old = addresses.current.pick(:path)
      leave_address
      address.save!
      MenuEntry.repoint old, address.path if old
    end
  end

  # An entry of the menu that waited for a page there leads to this one.
  def add_short_address(new_path)
    claim Address.new(path: new_path, kind: "short", owner: self), take: false do |address|
      address.save!
      MenuEntry.repoint address.path, path if path
    end
  end

  def in_menu? = path.present? && MenuEntry.exists?(link: path)

  def follow_in_menu = (MenuEntry.refresh(path) if path)

  private

  def address_word = name.to_s.tr("_", " ").parameterize.presence || untitled_address

  def claim(address, take:)
    transaction(requires_new: true) do
      other = Address.find_by(path: address.path)
      next true if other&.current? && other.owner == self
      next refuse(address.path, :taken, other) if other&.current?
      next refuse(address.path, :leads_elsewhere, other) if other && other.owner != self && !take

      other&.destroy!
      if address.invalid?
        refuse address.path, address.errors.first.type
        raise ActiveRecord::Rollback
      end

      yield address
      reset_current_address
      addresses.reset
      follow_in_menu
      true
    end || false
  end

  # Nobody can have an address that was never public.
  def leave_address
    seen = editions.published.exists?
    addresses.current.each { seen ? it.former! : it.destroy! }
  end

  def refuse(path, reason, other = nil)
    errors.add :path, reason, message: I18n.t(reason, scope: "gestio.refusals.address", path:, name: other && (other.owner&.name || other.place))
    false
  end

  def stay_if_needed
    return unless needed?

    errors.add :base, :needed, message: why_needed
    throw :abort
  end

  def stay_in_menu
    return unless in_menu?

    errors.add :base, :in_menu, message: I18n.t("gestio.refusals.in_menu")
    throw :abort
  end
end
