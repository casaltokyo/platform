# The same activity on another day.
module Activity::Duplication
  extend ActiveSupport::Concern

  # What goes along besides the texts. Each record says in copy_to(activity, days:) how it does, where
  # days is how much later the new activity is. A part adds here what it hangs on an activity.
  COPIED = %i[rates]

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
      end
    end
  end

  private

  def days_until(moved_to) = (moved_to.to_date - starts_at.to_date).to_i

  def attributes_to_duplicate(moved_to:)
    days = days_until(moved_to)
    ends_at = moved_to + (self.ends_at - starts_at)
    super().merge(kind_name:, series_id:, venue_id:, needs_sign_up:, places:, starts_at: moved_to, ends_at:,
      responsible: still_here(responsible), second_responsible: still_here(second_responsible),
      sign_up_opens_at: sign_up_opens_at&.advance(days:), sign_up_closes_at: sign_up_closes_at&.advance(days:)&.then { [it, ends_at].min })
  end

  # "Sopar de Nadal 2026" becomes that of 2027.
  def title_to_duplicate(title, moved_to:) = title&.gsub(/\b#{starts_at.year}\b/, moved_to.year.to_s)

  def still_here(member) = (member unless member&.removed_at)
end
