# The box of the newsletter. It sits in pages that are stored, so its form has no token: whoever makes
# somebody else's browser send it gains nothing, because nothing here depends on who is signed in.
class Open::SubscriptionsController < Open::BaseController
  include SpamGuarded

  skip_forgery_protection only: :create
  before_action(only: %i[new create]) { not_found unless Consent.published?(:newsletter) }
  guarded_against_spam only: :create
  # So that nobody fills somebody's mail.
  rate_limit to: 5, within: 1.hour, only: :create, name: "asking for one", by: -> { Digest::SHA256.hexdigest(asked.email_address.to_s) }, with: :too_many_tries

  def new
    @request = SubscriptionRequest.new
  end

  # The answer says nothing about the address.
  def create
    question = Consent.question(:newsletter)
    return try_again(t(".text_changed")) unless params[:read] == question.read

    asked.attributes = question.to_consent.except(:sentence)
    asked.save ? redirect_to(subscription_sent_path, status: :see_other) : try_again
  end

  def show
  end

  private

  def asked = @request ||= SubscriptionRequest.new(params.expect(subscription_request: [:email_address]).merge(language: I18n.locale))

  def try_again(reason = nil)
    asked
    flash.now[:alert] = reason
    render :new, status: :unprocessable_content
  end

  def too_many_tries = redirect_to(new_subscription_path, status: :see_other, alert: t("open.too_many_tries"))
end
