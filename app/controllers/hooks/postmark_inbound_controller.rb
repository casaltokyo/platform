# The mail that the group of info@ sends on to Postmark.
class Hooks::PostmarkInboundController < Hooks::BaseController
  private

  def authentic? = password?(:postmark_webhook_password)
  def outside_id = params.require(:MessageID)
end
