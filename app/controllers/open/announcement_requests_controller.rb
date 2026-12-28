# The form where another group asks us to spread its news, which the community page shows in a frame.
class Open::AnnouncementRequestsController < Open::BaseController
  include SentByVisitors

  def new
    @announcement_request = Announcement::Request.new(email_address: Current.identity&.email_address)
  end

  private

  # Without the inbox nobody could answer.
  def open_for_writing? = super && Part.on?(:inbox)

  def asked
    @announcement_request ||= Announcement::Request.new(language: I18n.locale, **params.expect(announcement_request: %i[body email_address ends_on family_name given_name link organization title]))
  end
end
