class Gestio::Announcements::ApprovalsController < Gestio::BaseController
  include RecordWithTexts

  def create
    if @record.approve(by: Current.member, seen: params[:seen])
      redirect_to editor_path, status: :see_other, notice: t(Announcement.parts_off.empty? ? ".done" : ".done_unseen")
    else
      redirect_to editor_path, status: :see_other, alert: @record.obstacles.any? ? t(".refused") : t(".changed")
    end
  end

  def destroy
    @record.take_off
    redirect_to editor_path, status: :see_other, notice: t(".done")
  end
end
