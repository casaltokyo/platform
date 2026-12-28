require "test_helper"
require "support/paying"
require "support/sample_bookings"

class GestioPaymentsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
  end

  test "a member writes down a transfer and opens the PDF that the person got" do
    sign_in members(:anna)
    booking = confirmed(name: "Nora Prova", adults: 2)
    get gestio_payments_path
    assert_select "#unpaid li", 1
    assert_select "#unpaid li", /Nora Prova.*Castanyada/m

    form = css_select("#unpaid form").sole
    hidden = form.css("input[type=hidden]").to_h { [it["name"], it["value"]] }
    post form["action"], params: {**hidden, way: "transfer", received_at: Date.current.to_s}
    assert_redirected_to gestio_payments_path
    carry_out_all
    follow_redirect!
    assert_select "[role=status]", /La persona rebrà un correu/
    assert_select "#unpaid", 0
    assert_select "#received li", /Nora Prova.*Transferència.*apuntat per Anna Prova/m

    get css_select("#received a[href*=fitxers]").first["href"]
    assert_equal ["application/pdf", booking.last_payment.order_details.download], [response.media_type, response.body.b]
  end

  test "a mistake is undone, and what cannot be written down says why" do
    sign_in members(:anna)
    booking = confirmed
    post gestio_payments_path, params: {booking_id: booking.id, way: "cash", received_at: Date.tomorrow.to_s, seen: booking.total}
    follow_redirect!
    assert_equal "Aquesta data encara no ha arribat.", css_select("[role=alert]").text.squish

    post gestio_payments_path, params: {booking_id: booking.id, way: "cash", received_at: Date.current.to_s, seen: booking.total}
    follow_redirect!
    delete css_select("#received form").sole["action"]
    follow_redirect!
    assert_select "#unpaid li", 1
    assert_select "#received", 0
  end

  test "nobody owes anything for an activity that was cancelled, and money that comes anyway is written down apart" do
    sign_in members(:anna)
    booking = confirmed
    @activity.cancel by: members(:anna)
    get gestio_payments_path
    assert_select "#unpaid", 0
    assert_select "#of-cancelled li", 1

    post gestio_payments_path, params: {booking_id: booking.id, way: "transfer", received_at: Date.current.to_s, seen: booking.total}
    assert_no_difference(-> { mails.size }) { carry_out_all }
    follow_redirect!
    assert_select "[role=status]", "Apuntat: 3.000 ¥."
    assert_select "#of-cancelled", 0
    assert_select "#received li", 1
  end

  test "money of somebody who had cancelled is written down apart, and goes back" do
    sign_in members(:anna)
    booking = confirmed(name: "Nora Prova")
    booking.cancel
    get gestio_payments_path
    assert_select "#unpaid", 0
    assert_select "#given-up li", /Nora Prova.*cancel·lada el/m
    assert_select "#given-up input[name=amount]:not([value])"

    post gestio_payments_path, params: {booking_id: booking.id, way: "transfer", received_at: Date.current.to_s, seen: 0, amount: ""}
    follow_redirect!
    assert_select "[role=alert]", /Escriu tot el que havia de pagar/
    post gestio_payments_path, params: {booking_id: booking.id, way: "transfer", received_at: Date.current.to_s, seen: 0, amount: 3000}
    follow_redirect!
    assert_select "[role=status]", /Apuntat: 3\.000 ¥\. Com que havia cancel·lat a temps/
    assert_select "#given-up", 0
    assert_select "#received form[action='#{gestio_payment_path(booking.reload.last_payment)}'][data-turbo-confirm*='devolució']"
  end

  test "money that came online is in the list and cannot be undone there" do
    sign_in members(:anna)
    payment = paying
    stripe_says "payment_intent.succeeded", payment
    get gestio_payments_path
    assert_select "#received li", /Targeta/
    assert_select "#received form", 0

    delete gestio_payment_path(payment)
    assert_equal "succeeded", payment.reload.status
  end

  test "whoever has the link of the booking opens its PDF, and nobody else" do
    payment = paying
    stripe_says "payment_intent.succeeded", payment
    booking, other = payment.payable, confirmed
    get booking_path(secret: booking.secret)
    link = css_select("main a[href*=fitxers]").sole["href"]

    get link
    assert_equal payment.reload.order_details.download, response.body.b
    file = payment.order_details.attachment
    [private_file_path(file), private_file_path(id: file, secret: other.secret), private_file_path(id: file, secret: "")].each do |path|
      get path
      assert_response :not_found
    end
  end
end
