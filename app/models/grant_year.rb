# The year of the grant, from 1 October to 30 September. It is not the year of the Casal. Each one has
# two activities without a date, for what belongs to no other.
class GrantYear < ApplicationRecord
  FIRST_MONTH = 10

  has_settings :rate, :rate_option

  has_many :standing_activities, -> { in_order_of(:purpose, Activity::PURPOSES) }, class_name: "Activity", dependent: :restrict_with_error, inverse_of: :grant_year

  # Also those of outside entities, which count for the grant.
  has_many :expenses, dependent: :restrict_with_error

  normalizes :rate_option, with: -> { it.squish.presence }

  # How many yen an euro is, for the whole report of that year.
  validates :rate, numericality: {greater_than: 0}, allow_nil: true
  validates :rate_option, length: {maximum: 100}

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

    def last_day_of(date) = Date.new(first_year_of(date) + 1, FIRST_MONTH).yesterday

    def next_to_create = newest_first.pick(:starts_on)&.next_year&.year || first_year_of(Date.current)

    def name_of(year) = "#{year}-#{(year + 1).to_s.last 2}"

    private

    def first_year_of(date) = (date.month < FIRST_MONTH) ? date.year - 1 : date.year
  end

  def name = self.class.name_of(starts_on.year)
end
