# The justification of the grant of one year, from what is approved. Nothing of it is stored: it is worked out each
# time from the expenses, so a correction is in it at once. The platform writes no file of the Generalitat, because
# a script takes the checks of its cells away. A member pastes the rows.
#
#   report = GrantReport.new(grant_year)
#   report.line("L2").rows.blocks     # the text to paste
#   report.line("L2").progress        # how much is missing
#
# Everything in euros needs the rate of the year.
class GrantReport
  # What an activity adds to the income of a line, in euros. income_in is the other line or the other year that has its
  # income, and nil when it is here.
  Settlement = Data.define(:activity, :spent, :participants, :others, :income_in)

  attr_reader :grant_year, :left_out, :lines, :without_line

  delegate :euros, :rate, to: :grant_year

  def initialize(grant_year)
    @grant_year = grant_year
    expenses = grant_year.expenses.includes(:outside_entity, activity: :current_editions).order(:issued_on, :id).group_by(&:state)
    eligible, @left_out = expenses["approved"].to_a.partition(&:eligible?)
    waiting = expenses["sent"].to_a.select(&:eligible?)
    @lines = GrantLine::ALL.map { |name| Line.new(self, name, eligible.select { it.grant_line == name }, waiting.select { it.grant_line == name }) }
    @without_line = eligible.reject(&:grant_line)
  end

  def line(name) = lines.find { it.name == name }

  # What its activities brought in, each in one line, or the same money would be counted twice.
  def income_of(line) = settled_activities.fetch(line.name, []).index_with { income.fetch(it) }

  # The name of the line, or the year when it is not this one: a receipt can count for the year before its activity.
  def home_of_income(activity) = settled_activities.find { |_, those| those.include? activity }&.first || activity.counted_in

  def income_apart = income.except(*settled_activities.values.flatten).select { |_, brought| brought.total.positive? }

  # What the memorandum has to speak of: what was announced for everybody, and what has a row.
  def activities
    @_activities ||= (year_activities.select { it.kind.recap? && it.announced_at } | lines.flat_map(&:activities)).sort_by { [it.starts_at || grant_year.starts_on.beginning_of_day, it.id] }
      .tap { ActiveRecord::Associations::Preloader.new(records: it, associations: %i[grant_sample recap]).call }
  end

  # How many photos go with it, without those that were deleted or held back since.
  def photo_count_of(activity) = (activity.grant_sample&.photo_ids.to_a & sample_photos).size

  private

  def sample_photos = @_sample_photos ||= Photo.choosable.where(id: activities.flat_map { it.grant_sample&.photo_ids.to_a }).ids
  def year_activities = @_year_activities ||= grant_year.activities
  def income = @_income ||= Activity::Income.of(year_activities)

  # The usual line of the activity, unless all that was spent on it is in another one.
  def settled_activities
    @_settled_activities ||= year_activities.group_by do |activity|
      names = lines.select { it.activities.include? activity }.map(&:name)
      names.find { it == GrantLine.of(activity) } || names.first
    end.except(nil)
  end
end
