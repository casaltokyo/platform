# In the language of the booking. Booking::Message decides which one leaves and tries again when it fails.
class BookingMailer < ApplicationMailer
  # Whoever has a booking can still change it while the part is off, and those who wait get what becomes free.
  self.part = nil

  helper ActivitiesHelper, BookingsHelper, LanguageHelper, ApplicationHelper
  include ActionView::Helpers::NumberHelper
  include ActivitiesHelper
  include BookingsHelper

  before_action { @booking, @payment = params.values_at(:booking, :payment) }
  around_action(prepend: true) { |mailer, action| I18n.with_locale(mailer.params[:booking].language, &action) }

  def confirmation = write
  def change = write
  def waiting = write
  def offer = write
  def cancellation = write
  def money_received = write
  def payment_reminder = write

  # The places were gone, or nobody expected the money any more. It goes back without anybody asking.
  def payment_returned
    @refund = @payment.refunds.first
    @way = t(".ways.#{@payment.way}")
    @what = [name_of_activity(@booking.activity), *pieces_in_words(@booking.pieces_of(@payment))].join(", ")
    @received = l(@payment.received_at.to_date, format: :long)
    @gaps = [@way, @what, @payment.amount.to_fs(:delimited), @received]
    write template_name: action_name, subject: (t(".subject_not_expected", activity: name_of_activity(@booking.activity)) unless @refund.because_places_full?)
  end

  def refunded
    refund = params[:refund]
    intro = refund.by_hand? ? t(".by_hand") : t(".intro", way: t("booking_mailer.payment_returned.ways.#{refund.payment.way}"))
    write_about_money refund.amount, intro:, words: refund.note
  end

  def refund_by_hand = write_about_money(params[:refund].amount, intro: t(".intro"), words: params[:refund].note)
  def refund_refused = write_about_money(params[:refund_request].amount, intro: t(".intro"), words: params[:refund_request].answer)

  private

  def write_about_money(amount, intro:, words:)
    @amount, @opening, @words = amount, intro, words
    write template_name: "refund"
  end

  # The board looks at the site with invented people for weeks, and their mail must not fill the incidents.
  def write(template_name: "booking", subject: nil)
    @coming_back = params[:refund] || params[:refund_request]
    attach_order_details if @payment
    # Nobody is expected any more when it leaves after the activity.
    @intro = (@payment && @booking.activity.finished?) ? "money_received" : action_name
    return unless @booking.email_address && PostmarkGateway.reaches?(@booking.email_address)

    mail to: @booking.email_address, subject: subject || default_i18n_subject(activity: name_of_activity(@booking.activity)), template_name:
  end

  # The file is kept also when the mail does not leave, for the page of the booking and the workspace.
  def attach_order_details
    @issuer = LegalText.words_of("issuer") or raise ApplicationGateway::Unavailable.because(:issuer_missing)
    file = @payment.order_details_once(filename: "#{t "order_details.file"}.pdf") { Payment::OrderDetails.new(**order_details).pdf }
    attachments[file.filename.to_s] = file.download
  end

  def order_details
    rows = {
      "bookings.details.who" => [@booking.name&.then { it if Payment::OrderDetails.prints?(it) }, @booking.email_address].compact,
      "booking_mailer.payment_returned.what" => [name_of_activity(@booking.activity), *pieces_in_words(@booking.pieces_of(@payment), &:amount)],
      "bookings.details.when" => (when_and_where(@booking.activity) unless @refund),
      "order_details.amount" => [yen(@payment.amount)],
      "order_details.received" => [l(@payment.received_at.to_date, format: :long)],
      "order_details.way" => [t(@payment.way, scope: "bookings.details.paid_with")],
      "order_details.issuer" => on_lines(@issuer).lines(chomp: true)
    }.compact_blank.transform_keys { t it }

    if @refund then {title: t("order_details.not_accepted"), statement: t(@refund.reason, scope: "order_details", way: @way), rows:}
    else {title: t("order_details.title"), statement: t("order_details.accepted"), rows:}
    end
  end
end
