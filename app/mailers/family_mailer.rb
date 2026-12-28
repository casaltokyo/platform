# For the families of the Patufets, in the language of each person. Its words are the same for all of them, and only the
# way to stop these mails is of whoever gets it. GuestNotice::Batch sends it.
class FamilyMailer < ApplicationMailer
  # A change has to be known also while the part is off.
  self.part = nil

  helper ActivitiesHelper, BookingsHelper, FamilyMessagesHelper, GuestNoticesHelper, LanguageHelper, PatufetsHelper, ApplicationHelper
  include BookingsHelper
  include FamilyMessagesHelper

  around_action(prepend: true) { |mailer, action| I18n.with_locale(GuestNotice.language_of(mailer.params[:contact]), &action) }

  def notice
    @notice, contact = params.values_at(:notice, :contact)
    @way_out = family_messages_stop_url(secret: contact.identity.family_messages_secret)
    # The button that a mail program shows next to the sender.
    headers "List-Unsubscribe" => "<#{@way_out}>", "List-Unsubscribe-Post" => "List-Unsubscribe=One-Click"
    mail to: contact.email_address, subject: family_subject(@notice) do |format|
      format.text { render plain: without_gaps(render_to_string("family_mailer/notice", formats: :text)) }
      format.html
    end
  end
end
