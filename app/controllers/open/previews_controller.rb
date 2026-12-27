# For somebody without an account who is asked what they think of a text.
class Open::PreviewsController < Open::BaseController
  include ShowsDrafts

  opened_by_personal_link "preview"
  before_action -> { @record = @personal_link.subject }
end
