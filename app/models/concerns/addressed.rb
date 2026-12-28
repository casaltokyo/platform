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

  # That of the links in mails.
  def self.site = Rails.application.routes.url_helpers.root_url(**ActionMailer::Base.default_url_options)

  included do
    has_many :addresses, as: :owner, dependent: :destroy
    has_one :current_address, -> { current }, as: :owner, class_name: "Address"

    class_attribute :shown_at, default: GENERAL
    class_attribute :folder, default: ""
    # For a title without Latin letters.
    class_attribute :untitled_address, default: "pagina"

    validates :hidden_at, absence: {message: ->(record, _) { record.why_needed }}, if: :needed?

    before_destroy :stay_in_menu, prepend: true
    after_save :follow_in_menu
  end

  class_methods do
    def shown_by(action, under:)
      self.shown_at = action
      self.folder = under
    end

    def on_site? = Part.on?(:public_site)
  end

  # The Catalan path. LanguageHelper#address_in gives it in another language.
  def path = current_address&.path

  # For what leaves the site, such as a mail or a calendar.
  def page_url(language) = URI.join(Addressed.site, Address.in_language(language.to_sym, path)).to_s

  # Nil while it is hidden or nothing is published.
  def visible_from = (shown_since if hidden_at.nil? && live_editions.any?)

  def has_page? = true

  # What visitors can do below the text: a partial, or nil.
  def below_text = nil
  # Between what opens the text and what explains it.
  def in_text = nil

  # The photo that stands for it in a list or in a social network, if somebody chose one.
  def picture = nil

  def visible? = visible_from.present? && !visible_from.future?

  # except holds addresses that wait for another record.
  def suggested_path(except: [])
    Address.numbered("#{folder}/#{address_word}").reject { it.in? except }.find(-> { raise "No free address like #{address_word}" }) { Address.new(path: it, kind: "current", owner: self).valid? }
  end

  def give_address(except: []) = has_page? && move_to(suggested_path(except:))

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

  def stay_in_menu
    return if needed? || !in_menu?

    errors.add :base, :in_menu, message: I18n.t("gestio.refusals.in_menu")
    throw :abort
  end
end
