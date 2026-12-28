require "test_helper"
require "support/donating"
require "support/paying"
require "support/rate_limits"
require "support/sample_bookings"

class DonationsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Donating
  include Paying
  include RateLimits
  include SampleBookings

  setup { LegalText.write_missing }

  test "the page says what the money is for, and has the form after its first words, in both languages" do
    FirstContent.create
    {"" => ["Ajuda al Casal. Fes un donatiu.", /contribueixes al desenvolupament/, /pagament per quotes/], "/ja" => ["ご寄付でカザルの活動をご支援ください", /役立てます/, /会費/]}.each do |language, (title, first, last)|
      get "#{language}/donatius"
      assert_response :success
      assert_match(/s-maxage/, response.headers["cache-control"])
      assert_select "h1", title
      assert_select "turbo-frame#donation[src='#{language}/donatius/import'] a[href='#{language}/donatius/import']"
      places = [first, "<turbo-frame", last].map { css_select("main").to_s.index it }
      assert_equal places.compact.sort, places
      assert_select "main a[href='https://www.es.emb-japan.go.jp/itpr_es/00_000378.html']", 1
      assert_select "header a[href='#{language}/donatius']"
    end
  end

  test "the form has the amounts of the site, and one box that says that it is a gift" do
    {"ca" => ["1.000 ¥", "50.000 ¥", "Altres", /És un donatiu/], "ja" => ["1,000円", "50,000円", "その他", /寄付です/]}.each do |language, (least, most, other, gift)|
      get new_donation_path(locale: (language unless language == "ca")), headers: {"Turbo-Frame" => "donation"}
      amounts = css_select("turbo-frame#donation fieldset label:has(input[type=radio])").map { it.text.squish }
      assert_equal [7, least, most, other], [amounts.size, amounts.first, *amounts.last(2)]
      assert_select "input[type=checkbox][required]:not([checked])", 1
      assert_select "#consent-text", gift
      assert_select "form[data-turbo-frame=_top]"
    end
  end

  test "49 yen are too little and 50 are enough, and what was typed stays" do
    send_donation other_amount: "49"
    assert_response :unprocessable_content
    assert_select "[role=alert]", /ha de ser de 50 ¥ o més/
    assert_select "input[value=other][checked]"
    assert_select "input[name='donation[other_amount]'][value='49']"
    assert_empty Donation.all

    send_donation other_amount: "50"
    assert_redirected_to new_payment_path
    assert_equal 50, Donation.sole.amount
  end

  test "an amount is understood as people write it, and one that is none is refused" do
    {"1.500.000" => 1_500_000, "3.000" => 3000, "3,000 ¥" => 3000, "５０００円" => 5000, " 700 " => 700, "¥ 1 500" => 1500}.each do |typed, amount|
      send_donation other_amount: typed
      assert_equal amount, Donation.order(:created_at).last.amount, typed
    end
    ["", "molt", "-500", "50.00", "1000,00", "1.0000", "12abc", "500円1000円", "500 1000", "9" * 30].each do |typed|
      assert_no_difference(-> { Donation.count }, typed) { send_donation other_amount: typed }
      assert_response :unprocessable_content
    end
    assert_no_difference(-> { Donation.count }) { send_donation chosen: "" }
  end

  test "above a million there is no PayPay, and up to it there is" do
    {"1000000" => %w[card paypay], "1000001" => %w[card]}.each do |amount, ways|
      send_donation other_amount: amount
      follow_redirect!
      assert_equal ways, css_select("form button[name=way][value]").pluck("value")
    end
    start_donation "paypay"
    assert_equal I18n.t("activerecord.errors.models.donation.attributes.base.way_to_pay", locale: :ca), response.parsed_body["problem"]

    parts(:card_payments).switch_off
    send_donation other_amount: "1000001"
    assert_select "[role=alert]", /és massa alt/
  end

  test "nobody gives without the box, a real address or an answer that they are a person" do
    send_donation chosen: "1000", consent: ""
    assert_select "[role=alert]", /marquis la casella/
    send_donation chosen: "1000", email_address: "nora"
    assert_response :unprocessable_content
    send_donation chosen: "1000", answer: "robot"
    assert_response :unprocessable_content
    assert_equal [0, 0], [Donation.count, Consent.count]
  end

  test "somebody pays in their language, and reads thanks once Stripe says that it came" do
    {"ca" => ["Dona 2.500 ¥", "Moltes gràcies!", /2\.500 ¥/], "ja" => ["2,500円を寄付する", "ありがとうございます", /2,500円/]}.each do |language, (button, thanks, amount)|
      send_donation(chosen: "2500", language:)
      follow_redirect!
      assert_select "form button[value=card]", button
      start_donation
      assert_response :success
      get payment_check_path(locale: (language unless language == "ca"))
      assert_select "h1", I18n.t("open.payments.show.title", locale: language)
      assert_select "meta[http-equiv=refresh]"

      stripe_says "payment_intent.succeeded", Payable.named(session[:paying]).payments.sole
      get payment_check_path(locale: (language unless language == "ca"))
      assert_select "h1", thanks
      assert_select "main p", amount
      assert_select "meta[http-equiv=refresh]", 0
      get new_payment_path
      assert_redirected_to payment_check_path
      reset!
    end
    given = Donation.first
    assert_equal ["Nora Prova", "nora@example.com"], [given.contact.name, given.contact.email_address]
    assert_equal [["donation", "donation", false], ["donation", "data_abroad", false]], given.contact.consents.order(:id).first(2).map { [it.form, it.sentence.purpose, it.proven] }
  end

  test "the page to pay says nothing about the person, lets Stripe in, and has no secret in its address" do
    send_donation chosen: "1000"
    follow_redirect!
    ["secret=", "Nora", "nora@example.com"].each { assert_not_includes response.body, it }
    assert_match %r{script-src 'self' https://js.stripe.com}, response.headers["Content-Security-Policy"]
    assert_equal new_payment_path, request.fullpath
    get payment_check_path
    assert_no_match(/stripe/i, response.headers["Content-Security-Policy"])
  end

  test "each start of a payment asks for a person, and one place has thirty tries in an hour" do
    send_donation chosen: "1000"
    start_donation answer: "robot"
    assert_response :unprocessable_content
    assert_empty Payment.all

    with_rate_limits do
      3.times do |number|
        given = donation
        get payment_door_path(secret: given.generate_token_for(:paying))
        10.times { start_donation donation: given, place: "203.0.113.7" }
        travel 1.minute
        assert_response :success, number
      end
      start_donation place: "203.0.113.7"
      assert_response :too_many_requests

      booking = held
      assert booking.go_to_pay(seen: booking.total, consent: Consent.read_in([booking.mail_question].compact))
      get payment_door_path(secret: booking.generate_token_for(:paying))
      post_guarded payment_path, {way: "card", payable: booking.id, seen: booking.total}, place: "203.0.113.7"
      assert_response :success
      get payment_door_path(secret: Donation.last.generate_token_for(:paying))
      start_donation place: "203.0.113.8"
      assert_response :success
    end
  end

  test "whoever paid in another window reads thanks, and nothing more is charged" do
    send_donation chosen: "1000"
    given = Donation.sole
    stripe_says "payment_intent.succeeded", given.begin_payment("card").tap(&:start)
    start_donation
    assert_equal({"paid" => true, "done_url" => payment_check_path}, response.parsed_body)

    other = donation
    start_donation donation: other
    assert_match(/un altre pagament/, response.parsed_body["problem"])
    assert_equal 1, Payment.count
  end

  test "whoever has paid reads thanks for that one, also when another window began a second one meanwhile" do
    send_donation other_amount: "700"
    start_donation
    done = URI(response.parsed_body["done_url"]).request_uri
    first = Donation.sole
    send_donation other_amount: "800"
    assert_not_equal first.key_to_pay, session[:paying]

    stripe_says "payment_intent.succeeded", first.payments.sole
    get done
    follow_redirect!
    assert_select "h1", "Moltes gràcies!"
    assert_select "main p", /700 ¥/
  end

  test "the page that waits goes on with its own donation when another window begins a second one" do
    send_donation other_amount: "700"
    start_donation
    get payment_check_path
    first = Donation.sole
    again = css_select("meta[http-equiv=refresh]").sole["content"].delete_prefix("4;url=")
    send_donation other_amount: "800"

    get again
    follow_redirect!
    assert_select "meta[http-equiv=refresh]"
    stripe_says "payment_intent.succeeded", first.payments.sole
    get again
    follow_redirect!
    assert_select "main p", /700 ¥/
  end

  test "whoever goes back from the page to pay reads that nothing came, and can go on" do
    send_donation chosen: "1000"
    get leave_payment_path
    follow_redirect!
    assert_select "h1", "No hem rebut el donatiu"
    assert_select "main a[href='#{new_payment_path}']"
  end

  test "whoever comes back from PayPay in another browser finds the donation, for an hour" do
    send_donation chosen: "1000"
    start_donation "paypay"
    door = URI(response.parsed_body["return_url"]).request_uri
    reset!
    get "#{door}&redirect_status=succeeded"
    assert_redirected_to payment_check_path
    get "#{door}&redirect_status=failed"
    follow_redirect!
    assert_select "[role=alert]", I18n.t("open.payments.refusals.general", locale: :ca)

    reset!
    travel 61.minutes
    [door, new_payment_path, payment_check_path].each do |path|
      get path
      assert_redirected_to booking_path
    end
  end

  test "a payment that ended offers another try, and one with too many cards does not" do
    send_donation chosen: "1000"
    given = Donation.sole
    given.begin_payment("card").update!(status: "cancelled", state: "done")
    get payment_check_path
    assert_select "main a[href='#{new_payment_path}']"

    given.payments.sole.update! refused_cards: 5
    get new_payment_path
    follow_redirect!
    assert_select "main a[href='#{new_payment_path}']", 0
    assert_select "main p", /info@casal.tokyo/
  end

  test "somebody who is signed in gives as themselves" do
    sign_in identities(:carla)
    identities(:carla).update! contact: contacts(:roger)
    send_donation chosen: "1000", email_address: "altra@example.com"
    assert_equal contacts(:roger), Donation.sole.contact
    assert_equal [true], Donation.sole.contact.consents.where(form: "donation").pluck(:proven).uniq

    get new_donation_path
    assert_select "#consent-text > div", 1
    assert_select "#consent-text", /És un donatiu/
  end

  test "without a way to pay or a text of the board the form gives an address" do
    get new_donation_path
    consent = css_select("input[name=consent]").first["value"]
    [LegalText.donation, LegalText.data_abroad].each do |sentence|
      sentence.sole.editions.update_all state: "archived"
      get new_donation_path
      assert_response :success
      assert_select "form[action*=donatius]", 0
      assert_select "turbo-frame#donation a[href='mailto:info@casal.tokyo']"
      sentence.sole.editions.update_all state: "live"
    end

    get new_donation_path
    assert_select "form[action*=donatius]"
    only_paid_later
    get new_donation_path
    assert_select "form[action*=donatius]", 0
    assert_no_difference(-> { Donation.count }) { post_guarded donation_path, {consent:, donation: {chosen: "1000", email_address: "nora@example.com"}} }
    assert_response :unprocessable_content
    assert_select "a[href='mailto:info@casal.tokyo']"
  end

  test "the board sees donations and sign-ups in one list, and gives one back" do
    paying.then { stripe_says "payment_intent.succeeded", it }
    given = donated(5000, name: "Nora Prova")
    nameless = donated(700)
    sign_in members(:anna)
    get gestio_payments_path
    assert_select "#received li", 3
    assert_select "#received li", /Nora Prova\s+Donatiu/
    assert_select "#received li", /Persona Prova\s+Castanyada/
    assert_select "#received h3", nameless.email_address

    get new_gestio_payment_refund_path(given.payments.sole)
    assert_equal %w[double mistake other], css_select("input[type=radio]").pluck("value")
    assert_select "form p", "Els diners tornen pel mateix mitjà amb què es van pagar."
    STRIPE.refuses_refunds = "charge_expired_for_refund"
    post gestio_payment_refund_path(given.payments.sole), params: {seen: 5000, refund: {amount: "5000", reason: "double", note: "Dues vegades"}}
    follow_redirect!
    assert_select "#refunds li", /Nora Prova\s+Donatiu/
    carry_out_all
    get gestio_reimbursement_path(given.contact.pending_reimbursement)
    assert_select "li", /Devolució d'un donatiu\s+Donatiu/
  end

  test "the editor of the page says why it cannot be hidden" do
    FirstContent.create
    sign_in members(:anna)
    get gestio_page_text_path(Page.donations.sole, "ca")
    assert_select "main p", /És la pàgina de donatius/
    assert_not Page.donations.sole.update(hidden_at: Time.current)
  end

  test "the name and the address of whoever gives stay out of the log" do
    log = StringIO.new
    Rails.logger.broadcast_to(logger = ActiveSupport::Logger.new(log))
    send_donation chosen: "1000"
    assert_includes log.string, "/donatius/import"
    %w[Nora nora@example.com].each { assert_not_includes log.string, it }
  ensure
    Rails.logger.stop_broadcasting_to logger
  end
end
