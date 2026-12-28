# What the report of the grant takes from an activity.
module Activity::Justified
  extend ActiveSupport::Concern

  included do
    has_one :grant_sample, dependent: :destroy, inverse_of: :activity
  end

  def memorandum = GrantReport::Memorandum.new(self)
end
