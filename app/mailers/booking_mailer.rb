# In the language of the booking. Booking::Message decides which one leaves and tries again when it fails.
class BookingMailer < ApplicationMailer
  # Whoever has a booking can still change it while the part is off, and those who wait get what becomes free.
  self.part = nil

  helper ActivitiesHelper, BookingsHelper, LanguageHelper, ApplicationHelper
  include BookingsHelper

  before_action { @booking = params[:booking] }
  around_action(prepend: true) { |mailer, action| I18n.with_locale(mailer.params[:booking].language, &action) }

  def confirmation = write
  def change = write
  def waiting = write
  def offer = write
  def cancellation = write

  private

  # The board looks at the site with invented people for weeks, and their mail must not fill the incidents.
  def write
    return unless @booking.email_address && PostmarkGateway.reaches?(@booking.email_address)

    mail to: @booking.email_address, subject: default_i18n_subject(activity: name_of_activity(@booking.activity)), template_name: "booking"
  end
end
