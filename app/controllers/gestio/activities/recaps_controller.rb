class Gestio::Activities::RecapsController < Gestio::BaseController
  include OneActivity

  before_action -> { @recap = @activity.recap || Recap.begin_for(@activity) }

  def show
  end

  def update
    saved = @recap.save_and_finish(params.expect(recap: %i[adults infants minors next_time report]), read: params[:settings_read], by: Current.member)
    return render(:show, status: :unprocessable_content) unless saved

    redirect_to gestio_activity_recap_path(@activity), status: :see_other, notice: t(".saved")
  end
end
