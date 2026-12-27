class Open::SessionsController < Open::BaseController
  def destroy
    close_session
    redirect_to sign_in_path, status: :see_other, notice: t(".closed")
  end
end
