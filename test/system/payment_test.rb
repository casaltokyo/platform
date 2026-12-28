require "application_system_test_case"
require "support/paying"
require "support/sample_bookings"
require "support/signing_up"

class PaymentOnAPhoneTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings
  include SigningUp

  NO_MONEY, UNKNOWN_REFUSAL, ACCEPTED = "4000 0000 0000 9995", "4000 0000 0000 0127", "4242 4242 4242 4242"

  setup do
    LegalText.write_missing
    page.current_window.resize_to 390, 844
  end

  teardown { page.current_window.resize_to 1400, 1400 }

  test "a card that is refused says why in the language of the page, and the next one pays" do
    {"ca" => ["La targeta no té prou saldo", "El número de la targeta no és correcte"], "ja" => ["カードの残高が不足しているか", "カード番号が正しくありません"]}.each do |language, (no_money, wrong_number)|
      go_to_pay language
      pay_with "4242"
      assert_selector "[role=alert]", text: wrong_number
      pay_with NO_MONEY
      assert_selector "[role=alert]", text: no_money
      pay_with UNKNOWN_REFUSAL
      assert_selector "[role=alert]", text: I18n.t("open.payments.refusals.general", locale: language)
      assert_no_sideways_scroll

      pay_with ACCEPTED
      assert_selector "h1", text: I18n.t("open.payments.show.title", locale: language)
      payment = Payment.order(:created_at).last
      assert_equal "held", payment.payable.state

      stripe_says "payment_intent.succeeded", payment
      assert_selector "h1", text: I18n.t("open.bookings.show.titles.confirmed", locale: language), wait: 10
    end
    assert_equal 2, Payment.count
  end

  test "whoever presses again in a window that was left open after paying in another sees that they are coming" do
    go_to_pay "ca"
    payment = Booking.last.begin_payment("card").tap(&:start)
    stripe_says "payment_intent.succeeded", payment
    pay_with ACCEPTED
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.confirmed", locale: :ca)
    assert_equal 1, Payment.count
  end

  test "the button of a wallet pays, and says which one it was" do
    go_to_pay "ca"
    click_on "Google Pay"

    assert_selector "h1", text: I18n.t("open.payments.show.title", locale: :ca)
    assert_equal ["google_pay", "open"], Payment.sole.values_at(:way, :status)
  end

  test "PayPay opens, and whoever comes back waits for the confirmation" do
    go_to_pay "ca"
    find("button[value=paypay]:enabled").click

    assert_selector "h1", text: I18n.t("open.payments.show.title", locale: :ca)
    assert_equal ["paypay", "open"], Payment.sole.values_at(:way, :status)
  end

  test "what the server refuses is said above the form, and the buttons can be pressed again" do
    go_to_pay "ca"
    STRIPE.fail_with ApplicationGateway::Unavailable.new("Stripe: APIConnectionError")
    pay_with ACCEPTED
    assert_selector "[role=alert]", text: "Ara mateix no es pot pagar en línia"
    STRIPE.fail_with nil
    pay_with ACCEPTED

    assert_selector "h1", text: I18n.t("open.payments.show.title", locale: :ca)
  end

  private

  def go_to_pay(language)
    booking = held(adults: 2, aprons: 1, language:)
    visit "#{"/ja" if language == "ja"}/la-meva-inscripcio?secret=#{CGI.escape booking.secret}"
    choose I18n.t("bookings.details.ways.online", ways: nil, locale: language).delete_suffix("）").strip, exact: false
    click_on I18n.t("open.bookings.show.confirm_paid", total: nil, locale: language).strip[..8], exact: false
    assert_selector "h1", text: I18n.t("open.payments.new.title", locale: language)
    assert_selector "button[value=card]:enabled"
    # The script of Stripe can read where the person came from.
    assert_equal "#{URI(current_url).origin}/", evaluate_script("document.referrer")
    assert_no_sideways_scroll
  end

  def pay_with(number)
    find("#card-number input").set number
    find("button[value=card]:enabled").click
  end

  def assert_no_sideways_scroll = assert(evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"))
end
