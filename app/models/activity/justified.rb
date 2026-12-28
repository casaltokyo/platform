# What the report of the grant takes from an activity.
module Activity::Justified
  extend ActiveSupport::Concern

  included do
    has_one :grant_sample, dependent: :destroy, inverse_of: :activity
  end

  # The grant year where its money belongs, or nil when the board has not created it.
  def counted_in = grant_year || GrantYear.of(starts_at.to_date)

  def memorandum = GrantReport::Memorandum.new(self)
end
