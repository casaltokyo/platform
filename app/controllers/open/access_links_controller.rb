# The link of the mail. Programs that check mail follow links, so opening it only shows a button.
class Open::AccessLinksController < Open::BaseController
  rate_limit to: 30, within: 15.minutes, only: :create, with: :too_many_tries

  def show
    @access_code = AccessCode.from_link(params[:secret])
  end

  def create
    if (identity = AccessCode.from_link(params[:secret])&.use)
      enter_by_email identity
    else
      redirect_to access_link_path, status: :see_other
    end
  end
end
