require "test_helper"
require "support/sample_bookings"

# A refund of a later year stays for a year after its payment is gone, and a reimbursement after both.
class RefundWithoutPaymentTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include SampleBookings

  setup do
    LegalText.write_missing
    contact = contacts(:merce)
    booking = confirmed(contact:, email_address: contact.email_address)
    assert booking.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna))
    @refund = booking.payments.sole.return_money("requested", amount: 500)
    @reimbursement = @refund.reload.reimbursement
    assert @reimbursement.pay(seen: @reimbursement.mark, paid_by: members(:anna), paid_on: Date.current, payment_method: "transfer")
    @refund.reload.outlive_payment
    sign_in members(:bernat)
  end

  test "the lists of the refunds and the reimbursement still open" do
    get gestio_reimbursement_path(@reimbursement)
    assert_response :success
    assert_select "main", /Devolució d'un pagament d'un any anterior/

    get gestio_refunds_path
    assert_select "##{dom_id @refund}", /Tornat el .*, amb un reemborsament/
    @refund.update_columns by_hand: false
    get gestio_refunds_path
    assert_select "##{dom_id @refund} p", /\ATornat el [^(]+\z/
    assert_select "##{dom_id @refund}", text: /missing/i, count: 0
  end

  test "a reimbursement whose pieces are gone does not say that they changed" do
    @refund.update_columns amount: 400
    get gestio_reimbursements_path
    assert_select "##{dom_id @reimbursement}", /ara sumen/
    @refund.destroy!
    get gestio_reimbursements_path
    assert_select "##{dom_id @reimbursement}", 1
    assert_select "##{dom_id @reimbursement}", text: /ara sumen/, count: 0
  end
end
