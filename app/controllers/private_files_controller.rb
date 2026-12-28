# The files of the private store. One that does not exist and one that this person may not open get the
# same answer.
class PrivateFilesController < ApplicationController
  include Authentication
  include SendsFiles

  SHOWN = %w[application/pdf image/jpeg image/png]

  before_action :resume_session

  def show
    attachment = ActiveStorage::Attachment.find_by(id: params[:id])
    raise ActionController::RoutingError, "Not Found" unless attachment && attachment.service_name != StoredFile::PUBLIC && may_open?(attachment)

    # Any other type could run in the browser with the session of whoever opens it. What came with a mail is of anybody.
    shown = attachment.content_type.in?(SHOWN) && !attachment.record.is_a?(Message)
    send_from_disk attachment.blob, content_type: shown ? attachment.content_type : "application/octet-stream",
      disposition: ActionDispatch::Http::ContentDisposition.format(disposition: shown ? "inline" : "attachment", filename: attachment.filename.sanitized)
  end

  private

  # The one place that says who may open a file. attachment.record is what the file belongs to, such as
  # a Photo. A part whose files somebody else may open too adds its rule here.
  def may_open?(attachment) = Current.member.present? || sent_with_this_link?(attachment) || paid_with_this_link?(attachment)

  # Whoever sent a receipt with a personal link sees it again with the same one, while the page of the link is there.
  def sent_with_this_link?(attachment)
    return false unless Part.on?(:expenses) && attachment.record.is_a?(Expense) && attachment.name.in?(%w[receipt picture])

    link = PersonalLink.open(params[:secret], task: OutsideEntity::LINK_TASK)
    link.present? && attachment.record.personal_link == link
  end

  def paid_with_this_link?(attachment)
    attachment.record.is_a?(Payment) && attachment.record.payable.then { it == it.class.from_link(params[:secret]) }
  end
end
