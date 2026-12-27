# For somebody without an account who is asked what they think of a text.
class Open::PreviewsController < Open::BaseController
  include ShowsDrafts

  opened_by_personal_link "preview"
  before_action -> { @record = @personal_link.subject }
  # An activity that has become internal is for the board alone, also for whoever still has a link.
  before_action -> { not_found unless @record.has_page? }
end
