# In the language of the page where the person gave. Donation::Message decides which one leaves.
class DonationMailer < ApplicationMailer
  # Whoever has paid hears of it also when the board switches the payments off.
  self.part = nil

  helper ActivitiesHelper, BookingsHelper

  before_action { @donation, @refund = params.values_at(:donation, :refund) }
  around_action(prepend: true) { |mailer, action| I18n.with_locale(mailer.params[:donation].language, &action) }

  def thanks
    @payment = @donation.payments.find(&:money_succeeded?)
    write
  end

  def refunded
    @opening = @refund.by_hand? ? t("booking_mailer.refunded.by_hand") : t("booking_mailer.refunded.intro", way: t(@refund.payment.way, scope: "booking_mailer.payment_returned.ways"))
    write template_name: "refund"
  end

  def refund_by_hand
    @opening = t("booking_mailer.refund_by_hand.intro")
    write template_name: "refund"
  end

  private

  # The person can have been deleted, and invented people of the site that is tried get no mail.
  def write(**)
    mail(to: @donation.email_address, **) if @donation.email_address && PostmarkGateway.reaches?(@donation.email_address)
  end
end
