# Leads to the page to pay from an address that carries a secret, and leaves the secret behind: that page loads a
# script of Stripe, which can read its address. People also come back here from PayPay and from their bank, perhaps
# in another browser.
class Open::PaymentDoorsController < Open::BaseController
  def show
    payable = payables.find_by_token_for(:paying, params[:secret]) or return redirect_to(path_without_it, status: :see_other)

    session[session_key] = payable.id
    # What the address says is only a hint for the next page. Stripe tells the server itself whether it was paid.
    case params[:redirect_status]
    when nil then redirect_to path_to_pay, status: :see_other
    when "failed" then redirect_to path_to_pay, status: :see_other, alert: t("open.payments.refusals.general")
    else redirect_to path_to_wait, status: :see_other
    end
  end

  private

  def payables = Booking
  def session_key = :paying
  def path_to_pay = new_payment_path
  def path_to_wait = payment_check_path
  def path_without_it = booking_path
end
