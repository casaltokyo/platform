# Where a person chooses the subjects or leaves them all, from the link of any mail. The link has no end: a mail
# is read years later, and leaving has to work then too.
class Open::PreferencesController < Open::BaseController
  before_action { @contact = Identity.from_newsletter(params[:secret])&.contact }

  def show
    @question = Consent.question(:newsletter) if Consent.published?(:newsletter)
  end

  def update
    return redirect_to(preferences_path, status: :see_other) unless @contact

    chosen, shown = params.values_at(:subjects, :shown).map { Subscription::SUBJECTS & Array(it) }
    if @contact.choose_subjects(chosen, shown:, read: params[:read])
      flash.notice = @contact.subjects.any? ? t(".saved") : t(".left")
    else
      flash.alert = t(".text_changed")
    end
    redirect_to preferences_path(secret: params[:secret]), status: :see_other
  end
end
