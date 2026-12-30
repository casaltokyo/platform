# Something that the Casal does: an outing, a dinner, a class, a meeting of the board. Its page, its
# place in the lists and its phases all come from here. Its texts have editions, like those of a post.
class Activity < ApplicationRecord
  # Only members read these, so they are in Catalan and not among the messages of Rails.
  def self.refusal(reason) = ->(*) { I18n.t(reason, scope: "gestio.activities.refusals", locale: :ca) }

  include PubliclyShown
  include Editioned
  include Addressed
  include HasPoster
  include Importable
  include Phase
  include SignUp
  include Places
  include Notices
  include UnpaidPlaces
  include Photographed
  include PhotoSending
  include SocialPosts
  include Plan
  include Reported
  include Justified
  include Duplication
  include Course
  include InGoogleCalendars
  include OfATerm

  # The two of each grant year that have no date, for what belongs to no activity.
  PURPOSES = %w[running adult_classes]

  shown_as "ac"
  shown_by "public/activities#show", under: "/activitats"
  self.untitled_address = "activitat"
  has_settings :path, :kind_name, :starts_at, :ends_at, :venue_id, :series_id, :term_id, :responsible_id, :second_responsible_id,
    :needs_sign_up, :sign_up_opens_at, :sign_up_closes_at, :places, :most_adults, :most_minors, :most_infants, :fewest, :bands_without_place, :asks,
    :rates, :pay_later, :pay_until, :refund_until, :poster_id

  belongs_to :series, optional: true
  belongs_to :venue, optional: true
  belongs_to :responsible, class_name: "Member", optional: true
  belongs_to :second_responsible, class_name: "Member", optional: true
  belongs_to :grant_year, optional: true
  has_many :expenses, dependent: :restrict_with_error
  has_many :activity_pairs, dependent: :delete_all
  has_many :pairs_as_old, class_name: "ActivityPair", foreign_key: :old_id, dependent: :delete_all, inverse_of: :old
  has_many :other_incomes, dependent: :restrict_with_error, inverse_of: :activity
  has_many :guest_exports, dependent: :delete_all
  has_many :ticket_codes, dependent: :destroy, inverse_of: :activity
  has_many :board_notices, as: :subject, dependent: :delete_all
  has_many :lesson_packs, dependent: :restrict_with_error
  has_many :donations, dependent: :restrict_with_error
  has_many :rates, -> { in_order }, dependent: :destroy, inverse_of: :activity

  accepts_nested_attributes_for :rates, allow_destroy: true

  # A form sends an empty text for nobody or nowhere, which is no identifier.
  normalizes :responsible_id, :second_responsible_id, :series_id, :venue_id, with: -> { it.presence }
  # The form has no seconds, and would change them with every other setting.
  normalizes :starts_at, :ends_at, :sign_up_opens_at, :sign_up_closes_at, with: -> { it.change(sec: 0) }

  validates :starts_at, :ends_at, presence: true, if: :dated?
  validates :ends_at, comparison: {greater_than: :starts_at, message: refusal(:before_start)}, if: -> { starts_at && ends_at }
  validates :ends_at, comparison: {less_than_or_equal_to: -> { Time.current }, message: refusal(:recap_published)}, if: -> { recap? && ends_at }
  validates :sign_up_closes_at, comparison: {greater_than: :sign_up_opens_at, message: refusal(:before_opening)}, if: -> { kind.sign_up != :never && sign_up_opens_at && sign_up_closes_at }
  validates :sign_up_closes_at, comparison: {less_than_or_equal_to: :ends_at, message: refusal(:after_end)}, if: -> { kind.sign_up != :never && sign_up_closes_at && ends_at }
  validates :sign_up_opens_at, comparison: {less_than: :starts_at, message: refusal(:after_start)}, if: -> { kind.sign_up != :never && sign_up_opens_at && !sign_up_closes_at && starts_at }
  validates :places, numericality: {only_integer: true, greater_than: 0}, allow_nil: true
  validates :grant_year, :purpose, presence: true, unless: :dated?
  validates :grant_year, :purpose, absence: true, if: :dated?
  validates :purpose, inclusion: PURPOSES, allow_nil: true
  validate :no_price_for_what_is_free
  # Deleted while the form offered it.
  validates :venue, presence: {message: refusal(:gone)}, if: -> { venue_id && venue_id_changed? }
  validates :series, presence: {message: refusal(:gone)}, if: -> { series_id && series_id_changed? }
  validate :price_stays_known, if: -> { details? && kind.price_needed? }
  validate :page_stays_public, on: :update

  # Whoever signed up before gets everything back if they can no longer come.
  before_update -> { self.moved_at = Time.current }, if: -> { announced_at && (starts_at_changed? || ends_at_changed? || venue_id_changed?) }
  after_update :follow_kind, if: :saved_change_to_kind_name?
  # The clock opens and closes the sign-up, and begins and ends the activity: nothing is saved then, and
  # the pages still have to be purged.
  after_save -> { times_that_show.each { EdgePurge.ask_at it, purge_tags } }, if: -> { has_page? && saved_changes.keys.intersect?(%w[kind_name starts_at ends_at sign_up_opens_at sign_up_closes_at]) }

  scope :dated, -> { where(kind_name: Kind.names(&:dated?)) }
  scope :upcoming, -> { where.not(ends_at: ..Time.current).order(:starts_at, :id) }
  scope :past, -> { where(ends_at: ..Time.current).order(starts_at: :desc, id: :desc) }
  scope :not_cancelled, -> { where(cancelled_at: nil) }
  scope :announced, -> { where(hidden_at: nil, announced_at: ..Time.current) }
  scope :shown_in, ->(language) { announced.where(kind_name: Kind.names(&:page?)).with_live_edition(language) }
  # who is :public or :board. The board sees the public ones too.
  scope :in_calendar, ->(who) { where(kind_name: Kind.names { it.calendar == :public || it.calendar == who }) }
  scope :for_calendar, -> { includes(:live_editions, :current_address, :venue) }
  scope :for_list, -> { for_calendar.includes(poster: :web_versions) }

  def self.on_site? = super && Part.on?(:activities)

  def kind = Kind.named(kind_name)
  delegate :dated?, to: :kind

  def has_page? = kind.page?

  # The assistant that translates is only for what will be public.
  def source_to_translate(language) = (super if has_page?)

  def name = purpose ? I18n.t(purpose, scope: "gestio.activities.purposes", locale: :ca) : super

  def likeness = Activity::Likeness.new(current_editions.map(&:name), starts_at, kind_name:)

  # Those that the form left empty go away. One that somebody else deleted after the form was read is written
  # again, and an age or a product that is there already keeps one row: whoever saves has seen what is
  # there, and a form can be sent twice.
  def rates_attributes=(attributes)
    sent_rates = attributes.to_h.values
    others = rates.reject { sent_rates.pluck("id").include?(it.id) }
    super(sent_rates.map do |sent|
      stored = rates.find { it.id == sent["id"] } || others.find { it.stands_for?(Rate.new(sent.slice("category", "name_ca", "name_ja"))) }
      others.delete stored
      sent.merge("id" => stored&.id, "_destroy" => sent.values_at("price", "name_ca", "name_ja").all?(&:blank?))
    end)
  end

  # Without a page it has no address, whatever the form says.
  def settings_unlike(other) = has_page? ? super : super.without(:path)

  private

  def shown_since = (announced_at if has_page?)

  # A dinner of every year has the same name each time.
  def address_word = super.then { it.match?(/\b20\d\d\b/) ? it : "#{it}-#{starts_at.year}" }

  def times_that_show = [sign_up_opens_at, sign_up_closes_at, starts_at, ends_at].compact.uniq.select(&:future?)

  def follow_kind
    if !has_page?
      addresses.destroy_all
      reset_current_address
    elsif path.nil?
      give_address
    end
  end

  def kept_rates = rates.reject(&:marked_for_destruction?)

  def no_price_for_what_is_free
    errors.add :rates, :of_free, message: self.class.refusal(:of_free) if !kind.payment? && kept_rates.any?
  end

  # Its page is public with a table of prices.
  def price_stays_known
    errors.add :rates, :no_price, message: self.class.refusal(:no_price) if kept_rates.none?
  end

  # Visitors have its address, and its page would be gone without a word.
  def page_stays_public
    errors.add :kind_name, :already_announced, message: self.class.refusal(:already_announced) if announced_at && !has_page?
  end
end
