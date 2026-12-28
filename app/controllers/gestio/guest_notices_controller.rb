class Gestio::GuestNoticesController < Gestio::BaseController
  before_action -> { @notice = GuestNotice.find(params[:id]) }

  # One of the mails of the manual fills the form, and counts when it is saved.
  def show
    @mail_text = MailText.find(params[:mail_text]) if params[:mail_text] && !@notice.decided?
  end

  def update
    if @notice.save_settings(params.expect(guest_notice: %i[body_ca body_ja]), read: params[:settings_read], by: Current.member)
      redirect_to gestio_guest_notice_path(@notice), status: :see_other, notice: t(".saved")
    elsif @notice.decided?
      redirect_to gestio_guest_notice_path(@notice), status: :see_other, alert: t("gestio.guest_notices.obstacles.decided")
    else
      render :show, status: :unprocessable_content
    end
  end

  def destroy
    outcome = @notice.dismiss(by: Current.member) ? {notice: t(".done")} : {alert: t("gestio.guest_notices.obstacles.decided")}
    redirect_to gestio_activity_guest_notices_path(@notice.activity), status: :see_other, **outcome
  end
end
