# Which activities can be the one with these names and this day. Sheets and pages were written by different people, so
# neither the words nor the day are always the same.
class Activity::Likeness
  NEAR = 21
  # They say nothing about which activity it is.
  COMMON = %w[amb casal catala del dels les per tokyo]

  Candidate = Data.define(:activity, :certain) do
    def certain? = certain
  end

  def initialize(names, starts_at, kind_name:)
    @names = names.map { words_of it }.reject(&:empty?)
    @date = starts_at.to_date
    @kind_name = kind_name
  end

  # When one is certain, only that one.
  def among(activities)
    near = activities.dated.where(starts_at: (@date - NEAR).beginning_of_day..(@date + NEAR).end_of_day)
    found = near.includes(:current_editions, :current_address, :imported_records).order(:starts_at, :id).filter_map { candidate it }
    found.select(&:certain?).presence || found
  end

  # All the words of one are in the other: "Sopar de Nadal 2026" and "Tió i sopar de Nadal".
  def alike?(activity)
    theirs = activity.current_editions.map { words_of it.name }.reject(&:empty?)
    @names.product(theirs).any? { |one, other| one <= other || other <= one }
  end

  private

  def candidate(activity)
    same_day, alike = activity.starts_at.to_date == @date, alike?(activity)
    if same_day && alike then Candidate.new(activity:, certain: true)
    elsif same_day ? both_public?(activity) : (alike && !session?(activity)) then Candidate.new(activity:, certain: false)
    end
  end

  # The sessions of a series have one name, and each is another.
  def session?(activity) = [@kind_name, activity.kind_name].include?("session")
  def both_public?(activity) = activity.has_page? && Activity::Kind.named(@kind_name).page?

  def words_of(name) = Contact.fold(name).scan(/\p{L}{3,}/).to_set - COMMON
end
