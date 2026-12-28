# Where a donation is paid. Whoever tries cards that are not theirs can begin as many donations as they like, so the
# tries of one place count together.
class Open::Donations::PaymentsController < Open::PayingController
  rate_limit to: 30, within: 1.hour, only: :create, name: "donating", with: :too_many_tries

  # Only the message of Stripe to the server says that the money has come, some seconds after the person has paid.
  def show
    @waiting = !@donation.paid? && @donation.paying?
  end

  private

  def find_payable
    @payable = @donation = Donation.find_by(id: session[:donating])
    redirect_to new_donation_path, status: :see_other unless @donation
  end

  def leave = redirect_to(donation_payment_check_path, status: :see_other)
  def paid_already? = @donation.paid?
  def begin_payment = @donation.begin_payment(params[:way])
  def door_url(**) = donation_payment_door_url(secret: token, **)
end
