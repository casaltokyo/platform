# For a mail about a payment, which carries the PDF with what the law asks for. The mailer has the payment in @payment,
# and in @refund the money that goes back when the order could not be accepted. It defines what_was_ordered, the rows
# about the order, and has the title and the statements of the PDF in its texts, under order_details.
module AttachesOrderDetails
  private

  # The file is kept also when the mail does not leave, for the page of the order and the workspace.
  def attach_order_details
    @issuer = LegalText.words_of("issuer") or raise ApplicationGateway::Unavailable.because(:issuer_missing)
    file = @payment.order_details_once(filename: "#{t "order_details.file"}.pdf") { Payment::OrderDetails.new(**order_details).pdf }
    attachments[file.filename.to_s] = file.download
  end

  def order_details
    rows = {
      **what_was_ordered,
      "order_details.amount" => [yen(@payment.amount)],
      "order_details.received" => [l(@payment.received_at.to_date, format: :long)],
      "order_details.way" => [t(@payment.way, scope: "bookings.details.paid_with")],
      "order_details.issuer" => on_lines(@issuer).lines(chomp: true)
    }.compact_blank.transform_keys { t it }

    if @refund then {title: t("not_accepted", scope: order_details_texts), statement: t(@refund.reason, scope: order_details_texts, way: @way), rows:}
    else {title: t("title", scope: order_details_texts), statement: t("accepted", scope: order_details_texts), rows:}
    end
  end

  def order_details_texts = "order_details"

  def name_for_order_details(name) = name&.then { it if Payment::OrderDetails.prints?(it) }

  def look_up_refund
    @refund = @payment.refunds.first
    @way = t(@payment.way, scope: "booking_mailer.payment_returned.ways")
    @received = l(@payment.received_at.to_date, format: :long)
  end
end
