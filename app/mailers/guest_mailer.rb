# In the language in which each one signed up. GuestNotice::Batch sends it.
class GuestMailer < ApplicationMailer
  # Whoever has a booking has to know what changes also while the part is off.
  self.part = nil

  helper ActivitiesHelper, BookingsHelper, GuestNoticesHelper, LanguageHelper, ApplicationHelper
  include BookingsHelper

  around_action(prepend: true) { |mailer, action| I18n.with_locale(mailer.params[:booking].language, &action) }

  def notice
    @notice, @booking = params.values_at(:notice, :booking)
    mail to: @booking.email_address, subject: t(@notice.kind, scope: "guest_mailer.subjects", activity: name_of_activity(@notice.activity))
  end
end
