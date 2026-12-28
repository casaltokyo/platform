# The mail that the group of info@ sends on to Postmark.
class Hooks::PostmarkInboundController < Hooks::BaseController
  before_action { head :ok unless Part.on?(:inbox) }

  private

  def authentic? = password?(:postmark_webhook_password)
  def outside_id = params.require(:MessageID)
end
