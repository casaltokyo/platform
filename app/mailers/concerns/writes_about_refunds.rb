# The mails about money that goes back, the same for all that can be paid. The mailer defines what, the name of what was
# paid, what_label, which says what kind of thing that is, and write.
module WritesAboutRefunds
  def refunded
    refund = params[:refund]
    intro = refund.by_hand? ? t("booking_mailer.refunded.by_hand") : t("booking_mailer.refunded.intro", way: t(refund.payment.way, scope: "booking_mailer.payment_returned.ways"))
    write_about_money refund.amount, intro:, words: refund.note
  end

  def refund_by_hand = write_about_money(params[:refund].amount, intro: t("booking_mailer.refund_by_hand.intro"), words: params[:refund].note)

  private

  def write_about_money(amount, intro:, words:)
    @what, @what_label, @amount, @opening, @words = what, what_label, amount, intro, words
    write template_name: "refund", template_path: "booking_mailer", subject: t("booking_mailer.#{action_name}.subject", activity: what)
  end
end
