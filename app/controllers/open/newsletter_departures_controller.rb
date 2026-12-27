# Leaves the subject of an issue with one press, or all of them when the link names none. Opening the link only
# shows the button, because many mail programs open the links of a mail by themselves. The link has no end.
class Open::NewsletterDeparturesController < Open::BaseController
  # The button that a mail program shows next to the sender posts here without a form of ours. The secret is
  # what proves who leaves.
  skip_forgery_protection only: :create

  before_action do
    @subject = params[:subject].presence
    # A link that was cut leaves nothing: without its subject it would leave them all.
    @contact = Identity.from_newsletter(params[:secret])&.contact if @subject.nil? || Subscription::SUBJECTS.include?(@subject)
  end

  def show
  end

  # Without a redirect, which a mail program does not follow.
  def create
    return render(:show, status: :not_found) unless @contact

    @contact.leave_newsletter because: :asked, subjects: @subject || Subscription::SUBJECTS
  end
end
