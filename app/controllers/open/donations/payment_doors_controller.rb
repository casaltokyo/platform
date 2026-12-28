class Open::Donations::PaymentDoorsController < Open::PaymentDoorsController
  private

  def payables = Donation
  def session_key = :donating
  def path_to_pay = new_donation_payment_path
  def path_to_wait = donation_payment_check_path
  def path_without_it = new_donation_path
end
