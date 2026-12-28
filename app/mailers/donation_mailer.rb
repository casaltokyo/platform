# In the language of the page where the person gave. Donation::Message decides which one leaves.
class DonationMailer < ApplicationMailer
  # Whoever has paid hears of it also when the board switches the payments off.
  self.part = nil

  helper ActivitiesHelper, BookingsHelper
  include WritesAboutRefunds

  before_action { @donation = params[:donation] }
  around_action(prepend: true) { |mailer, action| I18n.with_locale(mailer.params[:donation].language, &action) }

  def thanks
    @payment = @donation.payments.find(&:money_succeeded?)
    write
  end

  private

  def what = t("donation_mailer.refunds.which", day: l(@donation.created_at.to_date, format: :long))
  def what_label = t("donation_mailer.refunds.what")

  # The person can have been deleted, and invented people of the site that is tried get no mail.
  def write(**)
    mail(to: @donation.email_address, **) if @donation.email_address && PostmarkGateway.reaches?(@donation.email_address)
  end
end
