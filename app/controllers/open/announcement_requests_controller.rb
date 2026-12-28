# The form where another group asks us to spread its news, which the community page shows in a frame.
class Open::AnnouncementRequestsController < Open::BaseController
  include SpamGuarded

  # Without the inbox nobody could answer.
  before_action(only: %i[new create]) { render :unavailable unless Part.on?(:inbox) && Consent.published?(:data_abroad) }
  before_action(only: %i[new create]) { @questions = Consent.missing(:data_abroad, contact: known) }
  guarded_against_spam only: :create

  def new
    @announcement_request = Announcement::Request.new(email_address: Current.identity&.email_address)
  end

  def create
    return try_again unless asked.send_in(known:, questions: @questions, answer: params[:consent])

    redirect_to announcement_request_sent_path, status: :see_other
  end

  def show
  end

  private

  def known = Current.identity&.contact

  def asked
    @announcement_request ||= Announcement::Request.new(language: I18n.locale, **params.expect(announcement_request: %i[body email_address ends_on family_name given_name link organization title]))
  end
end
