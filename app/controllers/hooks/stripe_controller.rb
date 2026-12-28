class Hooks::StripeController < Hooks::BaseController
  private

  def authentic? = stripe_signature?(:stripe_webhook_secret)
  def outside_id = params[:id]
end
