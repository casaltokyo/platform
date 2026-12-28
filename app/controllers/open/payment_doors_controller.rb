# Leads to the page to pay from an address that carries a secret, and leaves the secret behind: that page loads a
# script of Stripe, which can read its address. People also come back here from PayPay and from their bank, perhaps
# in another browser.
class Open::PaymentDoorsController < Open::BaseController
  def show
    booking = Booking.find_by_token_for(:paying, params[:secret]) or return redirect_to(booking_path, status: :see_other)

    session[:paying] = booking.id
    # What the address says is only a hint for the next page. Stripe tells the server itself whether it was paid.
    case params[:redirect_status]
    when nil then redirect_to new_payment_path, status: :see_other
    when "failed" then redirect_to new_payment_path, status: :see_other, alert: t("open.payments.refusals.general")
    else redirect_to payment_check_path, status: :see_other
    end
  end
end
