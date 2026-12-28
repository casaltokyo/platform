require "application_system_test_case"
require "support/paying"

class DonationOnAPhoneTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include Paying

  setup do
    LegalText.write_missing
    FirstContent.create
    page.current_window.resize_to 390, 844
  end

  teardown { page.current_window.resize_to 1400, 1400 }

  test "somebody gives another amount than those that are offered, from the page of the site" do
    visit "/donatius"
    assert_no_field "Quant vols donar (¥)"
    choose "Altres", allow_label_click: true
    fill_in "Quant vols donar (¥)", with: "3.000"
    fill_in "e-mail", with: "nora@example.com"
    check "consent"
    assert_no_sideways_scroll
    click_on "Continua cap al pagament"

    assert_selector "main p", text: "Donatiu de 3.000 ¥"
    assert_no_sideways_scroll
    fill_in "card-number", with: "4242 4242 4242 4242"
    click_on "Dona 3.000 ¥"
    assert_selector "h1", text: I18n.t("open.payments.show.title", locale: :ca)
    stripe_says "payment_intent.succeeded", Payment.sole
    assert_selector "h1", text: "Moltes gràcies!", wait: 10
    assert_equal ["Donation", 3000, nil], [Payment.sole.payable_type, Payment.sole.amount, Donation.sole.name]
  end

  test "an amount that is too small is refused with what was typed, and one of those offered goes on in Japanese" do
    visit "/ja/donatius"
    choose "その他", allow_label_click: true
    fill_in "ご希望の金額（円）", with: "49"
    fill_in "メールアドレス", with: "nora@example.com"
    check "consent"
    click_on "お支払いに進む"
    assert_selector "[role=alert]", text: "50円以上"
    assert_field "ご希望の金額（円）", with: "49"

    choose "5,000円", allow_label_click: true
    assert_no_field "ご希望の金額（円）"
    check "consent"
    click_on "お支払いに進む"
    assert_selector "main p", text: "5,000円のご寄付"
  end

  private

  def assert_no_sideways_scroll = assert(evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"))
end
