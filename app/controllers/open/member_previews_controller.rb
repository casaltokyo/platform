# For whoever is writing. Outside the workspace, because a page of visitors has a language.
class Open::MemberPreviewsController < Open::BaseController
  signed_in_only
  before_action -> { raise ActionController::RoutingError, "Not Found" unless Current.member }

  include RecordWithTexts
  include ShowsDrafts
end
