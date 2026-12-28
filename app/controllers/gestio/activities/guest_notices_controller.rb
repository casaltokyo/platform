class Gestio::Activities::GuestNoticesController < Gestio::BaseController
  include OneActivity

  def index
    @notice = GuestNotice.new(activity: @activity, kind: "message")
  end

  def create
    @notice = GuestNotice.new(activity: @activity, kind: "message", **params.expect(guest_notice: %i[body_ca body_ja]))
    return render(:index, status: :unprocessable_content) unless @notice.save

    redirect_to gestio_guest_notice_path(@notice), status: :see_other
  end
end
