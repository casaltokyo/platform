# The link of the mail. Programs that check mail follow links, so opening it only shows a button.
class Open::SubscriptionConfirmationsController < Open::BaseController
  before_action { @request = SubscriptionRequest.from_link(params[:secret]) }

  def show
  end

  def create
    return redirect_to(subscription_confirmation_path, status: :see_other) unless @request

    first_time = @request.confirmed_at.nil?
    redirect_to preferences_path(secret: @request.confirm.newsletter_secret), status: :see_other, notice: (t(".done") if first_time)
  end
end
