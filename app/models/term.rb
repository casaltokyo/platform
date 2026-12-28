# A quarter of the Patufets, such as "Tardor 2026", with the sessions that the programme shows under it. It is on the
# site as soon as visitors can see one of its sessions.
class Term < ApplicationRecord
  include PubliclyShown
  include HasPoster

  # As they come in one year.
  SEASONS = %w[winter spring summer autumn]
  # Those that the programme shows: about a year.
  LATEST = 4

  shown_as "te"
  has_settings :season, :year, :poster_id

  has_many :sessions, -> { order(:starts_at, :id) }, class_name: "Activity", dependent: :restrict_with_error, inverse_of: :term

  has_many :guest_notices, dependent: :destroy, inverse_of: :term

  enum :season, SEASONS.index_by(&:itself), validate: true

  validates :year, numericality: {only_integer: true, in: 2000..2199}
  validates :season, uniqueness: {scope: :year, message: Activity.refusal(:term_taken)}

  scope :newest_first, -> { order(year: :desc).in_order_of(:season, SEASONS.reverse) }

  def self.on_programme(language) = where(id: Activity.shown_in(language).select(:term_id)).newest_first.limit(LATEST)

  def name(locale = I18n.locale) = I18n.t(season, scope: "terms.names", year:, locale:)
end
