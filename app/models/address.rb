# An address of the public site and the record that it leads to. One record has one current address,
# where its page is, and any number of others that redirect to it: former ones, short ones for posters,
# and those of the old site. A row never leads to another row, so there is no chain to follow.
#
# The path is the Catalan one, and Japanese is the same after /ja. An address of the old site that
# exists only in Japanese is written with its /ja.
class Address < ApplicationRecord
  include PubliclyShown
  include InGoogleCalendars

  # First words that belong to the server or to Cloudflare, that would be read as a language, that wait
  # for a part of the application, or that come before the addresses of one kind of record.
  RESERVED = %w[activitats assets blog ca cdn-cgi comunitat gestio ja]

  belongs_to :owner, polymorphic: true, optional: true

  enum :kind, %w[current former short wix].index_by(&:itself)

  # Two ways to write an accent, and capitals, are one address.
  normalizes :path, with: -> { "/#{it.unicode_normalize(:nfc).downcase.split("/").reject(&:empty?).join "/"}" }

  validates :path, uniqueness: true
  validates :path, format: %r{\A/([a-z0-9]+(-[a-z0-9]+)*(/|\z))*\z}, unless: -> { wix? || former? }
  # Some old addresses lead to a page that no record has, such as the list of posts.
  validates :place, absence: true, if: :owner_id
  validates :place, format: %r{\A/(?![/\\])[^?#\s]*\z}, unless: :owner
  validate :application_leaves_it_free, unless: -> { wix? || former? }

  class << self
    # The path, and then the same with 2, 3 and so on.
    def numbered(path) = (1..999).lazy.map { (it == 1) ? path : "#{path}-#{it}" }

    # The address that a visitor asked for, as the browser sends it. Nil when it leads nowhere.
    def leading_from(request_path)
      ways_to_find(request_path).lazy.filter_map { find_by(path: it) }.first
    end

    # The paths that can hold it, the most exact first: as it is, in Catalan, and everything below its first
    # word, which is written /word/*.
    def ways_to_find(request_path)
      path = decode(request_path)
      [path, catalan(path), catalan(path)[%r{\A/[^/]+/(?=.)}]&.concat("*")].compact.map { normalize_value_for :path, it }.uniq
    end

    def decode(request_path) = Rack::Utils.unescape_path(request_path).force_encoding("UTF-8")

    def in_language(locale, path)
      # A file has one address for both.
      return path if locale == I18n.default_locale || catalan(path) != path || path.start_with?(StoredFile.address_of(""))

      "/#{locale}#{path unless path == "/"}"
    end

    # A link that a member wrote: one to our own site is in the language of the page.
    def link_in(locale, link) = of_site?(link) ? in_language(locale, link) : link

    def of_site?(link) = link.match?(%r{\A/(?!/)})

    def catalan(path) = path.sub(%r{\A/(?:#{(I18n.available_locales - [I18n.default_locale]).join "|"})(?=[/?#]|\z)/?}, "/")

    # Whether the application itself answers there. Where a controller shows the record that has the
    # address, there is a page only if there is a record.
    def of_application?(path)
      !shows_record?(*Rails.application.routes.recognize_path(path).values_at(:controller, :action))
    rescue ActionController::RoutingError
      false
    end

    # The same, also while its part is off.
    def without_record?(path) = !shows_record?(*routes_at(path).first.split("#"))

    # The controllers that would answer, in order. Also those of a part that is off, which will need
    # their addresses when it goes on.
    def routes_at(path)
      Rails.application.routes.routes.select { it.defaults[:controller] && it.path.match?(path) }.map { it.defaults.values_at(:controller, :action).join "#" }
    end

    private

    def shows_record?(controller, action) = action == "show" && "#{controller}_controller".camelize.constantize.include?(AtAddress)
  end

  def edge_tags = owner_id ? [owner_type.constantize.edge_tag_of(owner_id)] : []

  # The Catalan path of the page it leads to, or nil while visitors may not see that.
  def destination = place || (owner.path if owner.class.on_site? && owner.visible?)

  private

  def changes_calendars? = owner_type == "Activity"

  def application_leaves_it_free
    routes = self.class.routes_at(path)
    free = current? ? routes.first == owner.class.shown_at : routes == [Addressed::GENERAL]
    folder = current? ? owner.class.folder : ""
    in_place = folder.empty? ? !path.split("/").second.in?(RESERVED) : path.start_with?("#{folder}/")
    errors.add :path, :used_by_application unless free && in_place
  end
end
