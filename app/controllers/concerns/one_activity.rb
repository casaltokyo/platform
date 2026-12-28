# A page about how one activity is prepared.
module OneActivity
  extend ActiveSupport::Concern

  included do
    before_action -> { @activity = Activity.dated.find(params[:activity_id]) }
  end
end
