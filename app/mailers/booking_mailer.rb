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

  # The places were gone, or nobody expected the money any more. It goes back without anybody asking.
  def payment_returned
    @payment = @booking.returned_payments.max_by(&:received_at)
    @refund = @payment.refunds.first
    @way = t(".ways.#{@payment.way}")
    @what = what_was_paid
    @received = l(@payment.received_at.to_date, format: :long)
    @gaps = [@way, @what, @payment.amount.to_fs(:delimited), @received]
    write template_name: action_name, subject: (t(".subject_not_expected", activity: name_of_activity(@booking.activity)) unless @refund.because_places_full?)
  end

  private

  def what_was_paid = [name_of_activity(@booking.activity), *by_kind(@booking.pieces).map { |label, alike| "#{label} × #{alike.size}" }].join(", ")

  # The board looks at the site with invented people for weeks, and their mail must not fill the incidents.
  def write(template_name: "booking", subject: nil)
    return unless @booking.email_address && PostmarkGateway.reaches?(@booking.email_address)

    mail to: @booking.email_address, subject: subject || default_i18n_subject(activity: name_of_activity(@booking.activity)), template_name:
  end
end
