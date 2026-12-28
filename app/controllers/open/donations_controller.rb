# The form to give money, which the page "Donatius" shows in a frame. The next page takes the payment.
class Open::DonationsController < Open::BaseController
  include SpamGuarded

  before_action { render :unavailable unless Payment.kinds_on.any? && %i[donation data_abroad].all? { Consent.published? it } }
  # Whoever gives again accepts again that it is a gift.
  before_action { @questions = Consent.missing(:donation) + Consent.missing(:data_abroad, contact: known) }
  guarded_against_spam only: :create

  def new
    @donation = Donation.new(chosen: Donation::AMOUNTS.first, name: known&.name, email_address: Current.identity&.email_address)
  end

  def create
    return try_again unless asked.send_in(known:, questions: @questions, answer: params[:consent])

    session[:donating] = @donation.id
    redirect_to new_donation_payment_path, status: :see_other
  end

  private

  def known = Current.identity&.contact

  def asked = @donation ||= Donation.new(params.expect(donation: %i[chosen email_address name other_amount]).merge(language: I18n.locale))
end
