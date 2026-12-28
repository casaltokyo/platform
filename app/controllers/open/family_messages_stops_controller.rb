# Stops the mails of the Patufets for one person of a family, and begins them again. Opening the link changes nothing,
# because many mail programs open the links of a mail by themselves. The link has no end.
class Open::FamilyMessagesStopsController < Open::BaseController
  # The button that a mail program shows next to the sender posts here without a form of ours. The secret is what proves
  # who it is.
  skip_forgery_protection only: :create

  before_action { @contact = Identity.from_family_messages(params[:secret])&.contact }

  def show
  end

  # Without a redirect, which a mail program does not follow.
  def create
    return render(:show, status: :not_found) unless @contact

    @contact.stop_family_messages
    render :show
  end

  def destroy
    @contact&.take_family_messages
    redirect_to family_messages_stop_path(secret: params[:secret]), status: :see_other
  end
end
