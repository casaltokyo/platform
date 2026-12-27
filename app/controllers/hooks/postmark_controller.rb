class Hooks::PostmarkController < Hooks::BaseController
  private

  def authentic? = password?(:postmark_webhook_password)

  # Some of its messages have no number. When Postmark sends one again, it is the same to the letter.
  def outside_id = [params[:RecordType], params[:ID] || Digest::SHA256.hexdigest(request.raw_post)].join(" ")
end
