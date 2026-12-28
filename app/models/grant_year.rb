# The year of the grant, from 1 October to 30 September. It is not the year of the Casal. Each one has
# two activities without a date, for what belongs to no other.
class GrantYear < ApplicationRecord
  FIRST_MONTH = 10

  # In euros. What was granted for each line, and what has to be spent on it to keep all of that.
  GRANTED, TO_JUSTIFY = %w[granted to_justify].map { |amount| GrantLine::ALL.index_with { "#{amount}_#{it.downcase}" } }
  AMOUNTS = GrantLine::ALL.flat_map { [GRANTED[it], TO_JUSTIFY[it]] }

  has_settings :rate, :rate_option, *AMOUNTS

  has_many :standing_activities, -> { in_order_of(:purpose, Activity::PURPOSES) }, class_name: "Activity", dependent: :restrict_with_error, inverse_of: :grant_year

  # Also those of outside entities, which count for the grant.
  has_many :expenses, dependent: :restrict_with_error

  normalizes :rate_option, with: -> { it.squish.presence }

  # How many yen an euro is, for the whole report of that year.
  validates :rate, numericality: {greater_than: 0}, allow_nil: true
  validates :rate_option, length: {maximum: 100}
  validates(*GRANTED.values, numericality: {greater_than_or_equal_to: 0}, allow_nil: true)
  validates(*TO_JUSTIFY.values, numericality: {greater_than: 0}, allow_nil: true)
  # The grant pays a part of what is spent, so one that is above it was typed in the wrong field.
  validate :grants_below_what_is_spent

  after_create -> { Activity::PURPOSES.each { |purpose| standing_activities.create! kind_name: "standing", purpose: } }

  scope :newest_first, -> { order(starts_on: :desc) }

  class << self
    # The one that begins in October of this year. Asked for twice, it is the same one.
    def beginning_in(year)
      starts_on = Date.new(year, FIRST_MONTH)
      transaction { create_or_find_by!(starts_on:) { it.ends_on = starts_on.next_year.yesterday } }
    end

    def of(date) = find_by(starts_on: ..date, ends_on: date..)

    # The one of a date, also when nobody has created it yet.
    def covering(date) = beginning_in(first_year_of(date))

    # The activity without a date that takes what is paid at that moment.
    def standing_at(time, purpose) = covering(time.to_date).standing_activities.find_by!(purpose:)

    def last_day_of(date) = Date.new(first_year_of(date) + 1, FIRST_MONTH).yesterday

    def next_to_create = newest_first.pick(:starts_on)&.next_year&.year || first_year_of(Date.current)

    def name_of(year) = "#{year}-#{(year + 1).to_s.last 2}"

    private

    def first_year_of(date) = (date.month < FIRST_MONTH) ? date.year - 1 : date.year
  end

  def name = self.class.name_of(starts_on.year)

  def granted(line) = self[GRANTED.fetch(line)]
  def to_justify(line) = self[TO_JUSTIFY.fetch(line)]

  def covers?(date) = date.between?(starts_on, ends_on)

  # As the sheet of the Generalitat does it for each row. A total is the sum of these, never the euros of a sum.
  def euros(yens) = (BigDecimal(yens) / rate).round(2)

  # The two without a date, and those that begin in it.
  def activities
    standing_activities.includes(:current_editions).to_a +
      Activity.dated.where(starts_at: starts_on.beginning_of_day..ends_on.end_of_day).includes(:current_editions).order(:starts_at, :id).to_a
  end

  private

  def grants_below_what_is_spent
    GrantLine::ALL.each do |line|
      next unless granted(line) && to_justify(line) && granted(line) > to_justify(line)

      errors.add GRANTED[line], :above_what_is_spent, message: I18n.t("gestio.grant_years.refusals.above_what_is_spent", locale: :ca)
    end
  end
end
