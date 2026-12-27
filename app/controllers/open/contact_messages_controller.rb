# The contact form, which the page "Contacte" shows in a frame: what it asks depends on who is signed in.
class Open::ContactMessagesController < Open::BaseController
  include SpamGuarded

  before_action(only: %i[new create]) { render :unavailable unless Consent.published?(:data_abroad) }
  before_action(only: %i[new create]) { @questions = Consent.missing(:data_abroad, contact: known) }
  guarded_against_spam only: :create

  def new
    @contact_message = ContactMessage.new(email_address: Current.identity&.email_address)
  end

  def create
    return try_again unless asked.send_in(known:, questions: @questions, answers: params[:consents])

    redirect_to contact_message_sent_path, status: :see_other
  end

  def show
  end

  private

  def known = Current.identity&.contact

  def asked = @contact_message ||= ContactMessage.new(params.expect(contact_message: %i[body email_address family_name given_name]).merge(language: I18n.locale))
end
