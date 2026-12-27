# The files of the private store. One that does not exist and one that this person may not open get the
# same answer.
class PrivateFilesController < ApplicationController
  include ActiveStorage::FileServer
  include Authentication

  SHOWN = %w[application/pdf image/jpeg image/png]

  before_action :resume_session

  def show
    attachment = ActiveStorage::Attachment.find_by(id: params[:id])
    raise ActionController::RoutingError, "Not Found" unless attachment && attachment.service_name != PublicFile::STORE && may_open?(attachment)

    # Any other type could run in the browser with the session of whoever opens it.
    shown = attachment.content_type.in? SHOWN
    serve_file attachment.service.path_for(attachment.key), content_type: shown ? attachment.content_type : "application/octet-stream",
      disposition: ActionDispatch::Http::ContentDisposition.format(disposition: shown ? "inline" : "attachment", filename: attachment.filename.sanitized)
  end

  private

  # The one place that says who may open a file. attachment.record is what the file belongs to, such as
  # a Photo. A part whose files somebody else may open too adds its rule here.
  def may_open?(attachment) = Current.member.present?
end
