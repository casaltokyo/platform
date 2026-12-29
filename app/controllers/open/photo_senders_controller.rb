# The first step for somebody who sends photos of an activity: who they are. It is the one that is guarded, because
# the photos that follow leave one by one.
class Open::PhotoSendersController < Open::BaseController
  include SpamGuarded

  opened_by_personal_link Activity::PhotoSending::LINK_TASK
  # The board has not published what whoever sends a photo agrees to.
  before_action { render :unavailable if PhotoSender.unpublished_texts.any? }
  # Also of whoever is signed in: the photos are not tied to a contact.
  before_action { @questions = Consent.missing(:photo_sending, :data_abroad) }
  guarded_against_spam only: :create

  def new
    @photo_sender = PhotoSender.new
  end

  def create
    return try_again unless asked.send_in(questions: @questions, answer: params[:consent])

    redirect_to photo_uploads_path(secret: @photo_sender.secret), status: :see_other
  end

  private

  def asked = @photo_sender ||= @personal_link.photo_senders.new(params.expect(photo_sender: [:name]).merge(test_data: @personal_link.test_data || Part.trying?))

  def too_many_tries = redirect_to(photo_sender_path(secret: params[:secret]), status: :see_other, alert: t("open.too_many_tries"))
end
