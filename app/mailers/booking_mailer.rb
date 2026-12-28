# In the language of the booking. Booking::Message decides which one leaves and tries again when it fails.
class BookingMailer < ApplicationMailer
  # Whoever has a booking can still change it while the part is off, and those who wait get what becomes free.
  self.part = nil

  helper ActivitiesHelper, BookingsHelper, LanguageHelper, ApplicationHelper
  include ActionView::Helpers::NumberHelper
  include ActivitiesHelper
  include BookingsHelper
  include AttachesOrderDetails
  include WritesAboutRefunds

  before_action { @booking, @payment = params.values_at(:booking, :payment) }
  around_action(prepend: true) { |mailer, action| I18n.with_locale(mailer.params[:booking].language, &action) }

  def confirmation = write
  def change = write
  def waiting = write
  def offer = write
  def cancellation = write
  def money_received = write
  def goes_ahead = write
  def called_off = write(template_name: "called_off")
  def payment_reminder = write

  # The places were gone, or nobody expected the money any more. It goes back without anybody asking.
  def payment_returned
    look_up_refund
    @what = [name_of_activity(@booking.activity), *pieces_in_words(@booking.pieces_of(@payment))].join(", ")
    @gaps = [@way, @what, @payment.amount.to_fs(:delimited), @received]
    write template_name: action_name, subject: (t(".subject_not_expected", activity: what) unless @refund.because_places_full?)
  end

  def refund_refused = write_about_money(params[:refund_request].amount, intro: t(".intro"), words: params[:refund_request].answer)

  private

  def what = name_of_activity(@booking.activity)
  def what_label = t("booking_mailer.payment_returned.what")

  # The board looks at the site with invented people for weeks, and their mail must not fill the incidents.
  def write(template_name: "booking", subject: nil, **)
    @coming_back = params[:refund] || params[:refund_request]
    attach_order_details if @payment
    # Nobody is expected any more when it leaves after the activity.
    @intro = (@payment && @booking.activity.finished?) ? "money_received" : action_name
    return unless @booking.email_address && PostmarkGateway.reaches?(@booking.email_address)

    mail to: @booking.email_address, subject: subject || default_i18n_subject(activity: what), template_name:, **
  end

  def what_was_ordered
    {
      "bookings.details.who" => [name_for_order_details(@booking.name), @booking.email_address].compact,
      "booking_mailer.payment_returned.what" => [name_of_activity(@booking.activity), *pieces_in_words(@booking.pieces_of(@payment), &:amount)],
      "bookings.details.when" => (when_and_where(@booking.activity) unless @refund)
    }
  end
end
