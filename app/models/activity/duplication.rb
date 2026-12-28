# The same activity on another day.
module Activity::Duplication
  extend ActiveSupport::Concern

  # What goes along besides the texts. Each record says in copy_to(activity, days:) how it does, where
  # days is how much later the new activity is. A part adds here what it hangs on an activity.
  COPIED = %i[rates budget_lines shopping_items suppliers tasks]

  YEAR = /(?<!\d)20\d\d(?!\d)/

  class_methods do
    def asked_to_duplicate = %i[starts_at]
  end

  # Its texts are all drafts, so somebody reads each again before it is public. The poster stays behind,
  # because it has the old date on it.
  def duplicate(by:, starts_at:)
    moved_to = starts_at.in_time_zone
    transaction do
      super(by:, moved_to:).tap do |copy|
        COPIED.each do |name|
          public_send(name).each { it.copy_to copy, days: days_until(moved_to) }
          copy.association(name).reset
        end
        # Its rates say what there is to book.
        copy.follow_bookings
      end
    end
  end

  private

  def days_until(moved_to) = (moved_to.to_date - starts_at.to_date).to_i

  def attributes_to_duplicate(moved_to:)
    ends_at = moved_to + (self.ends_at - starts_at)
    sign_up_opens_at, sign_up_closes_at = sign_up_to_duplicate(moved_to)
    super().merge(kind_name:, series_id:, venue_id:, needs_sign_up:, places:, starts_at: moved_to, ends_at:,
      bands_without_place:, most_adults:, most_minors:, most_infants:, fewest:, asks:, pay_later:,
      responsible: Member.if_current(responsible), second_responsible: Member.if_current(second_responsible),
      sign_up_opens_at:, sign_up_closes_at:, **deadlines_to_duplicate(moved_to))
  end

  def deadlines_to_duplicate(moved_to) = {pay_until:, refund_until:}.transform_values { it && it + (moved_to - starts_at) }

  # At the same hours as many days before. When it would then still be open as the copy
  # begins, as much time before as it was.
  def sign_up_to_duplicate(moved_to)
    dates = [sign_up_opens_at, sign_up_closes_at]
    opens, closes = dates.map { it&.advance(days: days_until(moved_to)) }
    last = closes || moved_to
    return [opens, closes] if last <= moved_to && (opens.nil? || opens < last)

    dates.map { it && it + (moved_to - starts_at) }
  end

  # "Sopar de Nadal 2026" becomes that of 2027, and "Curs 2026-2027" that of 2027-2028.
  def title_to_duplicate(title, moved_to:)
    years = title.to_s.scan(YEAR).map(&:to_i)
    return title unless years.include?(starts_at.year)

    title.gsub(YEAR) { ((it.to_i - starts_at.year).abs > 1) ? it : it.to_i + moved_to.year - starts_at.year }
  end
end
