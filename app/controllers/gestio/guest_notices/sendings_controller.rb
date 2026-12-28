class Gestio::GuestNotices::SendingsController < Gestio::BaseController
  def create
    notice = GuestNotice.find(params[:guest_notice_id])
    outcome =
      if notice.send_out(by: Current.member, seen: params[:seen])
        {notice: t(".done", count: notice.deliveries.count)}
      else
        {alert: notice.obstacles.any? ? t(".refused") : t(".changed")}
      end
    redirect_to gestio_guest_notice_path(notice), status: :see_other, **outcome
  end
end
