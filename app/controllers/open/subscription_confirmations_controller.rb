# The link of the mail. Programs that check mail follow links, so opening it only shows a button.
class Open::SubscriptionConfirmationsController < Open::BaseController
  before_action { @subscription_request = SubscriptionRequest.from_link(params[:secret]) }

  def show
  end

  def create
    first_time = @subscription_request&.confirmed_at.nil?
    identity = @subscription_request&.confirm
    return redirect_to(subscription_confirmation_path, status: :see_other) unless identity

    redirect_to preferences_path(secret: identity.newsletter_secret), status: :see_other, notice: (t(".done") if first_time)
  end
end
