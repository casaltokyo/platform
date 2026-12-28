# A place where activities are. The address is in Japanese, because whoever goes there shows it to a
# taxi or looks it up in a map.
class Venue < ApplicationRecord
  include PubliclyShown
  include InGoogleCalendars
  include Importable

  shown_as "ve"
  has_settings :name_ca, :name_ja, :address, :station_ca, :station_ja, :meeting_point_ca, :meeting_point_ja

  has_many :activities, dependent: :restrict_with_error

  normalizes :name_ca, :name_ja, :address, :station_ca, :station_ja, with: -> { it.squish.presence }
  normalizes :meeting_point_ca, :meeting_point_ja, with: -> { it.strip.presence }

  validates :name_ca, :name_ja, presence: true, length: {maximum: 100}
  validates :address, presence: true, length: {maximum: 200}
  validates :station_ca, :station_ja, length: {maximum: 100}
  validates :meeting_point_ca, :meeting_point_ja, length: {maximum: 500}

  # A visitor would miss it in one of the two languages.
  validates :station_ja, presence: true, if: :station_ca
  validates :station_ca, presence: true, if: :station_ja
  validates :meeting_point_ja, presence: true, if: :meeting_point_ca
  validates :meeting_point_ca, presence: true, if: :meeting_point_ja

  # The guests of what is still to come have to know it.
  after_update :tell_activities, if: -> { saved_changes.keys.intersect?(%w[address meeting_point_ca meeting_point_ja]) }

  scope :in_order, -> { order(:name_ca, :id) }

  def name(locale = I18n.locale) = in_language(name_ca, name_ja, locale)
  def station(locale = I18n.locale) = in_language(station_ca, station_ja, locale)
  def meeting_point(locale = I18n.locale) = in_language(meeting_point_ca, meeting_point_ja, locale)

  def name_and_address(name = self.name) = "#{name}, #{address}"

  def google_maps_url = "https://www.google.com/maps/search/?#{{api: 1, query: address}.to_query}"
  def apple_maps_url = "https://maps.apple.com/?#{{q: address}.to_query}"

  private

  def tell_activities
    before = self.class.new(attributes.merge(changed_attributes_before_save))
    activities.upcoming.not_cancelled.where.not(announced_at: nil).find_each { it.place_changed GuestNotice::Facts.of(it, venue: before) }
  end

  def changed_attributes_before_save = saved_changes.transform_values(&:first)

  def in_language(catalan, japanese, locale) = {ca: catalan, ja: japanese}.fetch(locale.to_sym)
end
