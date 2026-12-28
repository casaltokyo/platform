# The contact form, which the page "Contacte" shows in a frame: what it asks depends on who is signed in.
class Open::ContactMessagesController < Open::BaseController
  include SentByVisitors

  def new
    @contact_message = ContactMessage.new(email_address: Current.identity&.email_address)
  end

  private

  def asked = @contact_message ||= ContactMessage.new(params.expect(contact_message: %i[body email_address family_name given_name]).merge(language: I18n.locale))
end
