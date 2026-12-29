class Open::PhotoUploadsController < Open::BaseController
  # The browser sends each photo by itself.
  rate_limit to: 120, within: 1.minute, only: :create, with: -> { head :too_many_requests }
  before_action -> { @photo_sender = PhotoSender.open(params[:secret]) or not_found }
  # The board has published another text since, or taken one back.
  before_action :ask_again, unless: -> { @photo_sender.accepted? }

  def new
    @sent = @photo_sender.photo_uploads.count
  end

  # All together when the browser has no JavaScript.
  def create
    pictures = Array(params[:pictures]).grep(ActionDispatch::Http::UploadedFile)
    saved, @refused = pictures.map { PhotoUpload.receive it, from: @photo_sender }.partition(&:persisted?)
    @sent = @photo_sender.photo_uploads.count

    respond_to do |format|
      format.turbo_stream
      format.html do
        redirect_to photo_uploads_path(secret: params[:secret]), status: :see_other, notice: (t(".arrived") if saved.any?),
          alert: @refused.flat_map { it.errors.full_messages }.first(5).join(" ").presence
      end
    end
  end

  private

  def ask_again
    respond_to do |format|
      format.html { redirect_to photo_sender_path(secret: @photo_sender.personal_link.secret), status: :see_other }
      # The script that sends the photos would take a redirection for a photo that did not arrive.
      format.turbo_stream { render turbo_stream: turbo_stream.refresh }
    end
  end
end
