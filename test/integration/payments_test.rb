require "test_helper"
require "support/forgery_protection"
require "support/paying"
require "support/rate_limits"
require "support/sample_bookings"
require "support/signing_up"

class PaymentsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ForgeryProtection
  include Paying
  include RateLimits
  include SampleBookings
  include SigningUp

  SIX_THINGS = {
    "ca" => ["Adult (18+) × 2: 6.000 ¥", "7.200 ¥", "En línia: targeta, Apple Pay, Google Pay, PayPay", "El pagament en línia es cobra en el moment de pagar.", "29 d'octubre de 2126, 23:59", /Fins al 25 d'octubre de 2126, 16:00 pots cancel·lar/, "Un cop lliurats"],
    "ja" => ["大人（18歳以上） × 2: 6,000円", "7,200円", "オンライン決済（カード、Apple Pay、Google Pay、PayPay）", "2126年10月29日 23:59", /2126年10月25日 16:00までは/, "商品の返品"]
  }

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
  end

  test "in each language the page to pay repeats the six things of the law above every way to pay, and its buttons say what they do" do
    {"ca" => "Confirma la inscripció i paga 7.200 ¥", "ja" => "申し込みを確定して7,200円を支払う"}.each do |language, button|
      send_answers places: {adult: 2}, products: {rates(:chestnuts_apron).id => 1}, language: language
      choose_online
      assert_response :success
      assert_equal language, css_select("html").sole["lang"]

      page = css_select("main").text.squish
      SIX_THINGS.fetch(language).each { assert_operator page, :match?, it.is_a?(Regexp) ? it : /#{Regexp.escape it}/ }
      last = css_select("main dl, main form").map(&:name)
      assert_equal %w[dl form], last
      assert_select "form[data-controller='turnstile payment'] button[value=card]", button
      assert_select "form button[value=paypay]", /PayPay/
      assert_select "form [data-payment-target=wallets] p", /7[.,]200/
      assert_select "form label", 3
      reset!
    end
  end

  test "the address of the page to pay has no secret, and without a booking it leads away" do
    get new_payment_path
    assert_redirected_to booking_path

    send_answers
    choose_online
    assert_equal "/la-meva-inscripcio/pagament", request.fullpath
  end

  test "only the page to pay lets Stripe in, and it runs no script written in the page without its number" do
    send_answers
    choose_online
    policy = response.headers["Content-Security-Policy"]
    assert_match %r{script-src 'self' https://js.stripe.com https://\*.js.stripe.com https://challenges.cloudflare.com 'nonce-}, policy
    assert_no_match(/script-src[^;]*unsafe-inline/, policy)
    number = policy[/'nonce-([^']+)'/, 1]
    assert_select "script[type=importmap]"
    css_select("script:not([src]), script[type=importmap]").each { assert_equal number, it["nonce"] }
    assert_select "body[data-turbo=false]"
    assert_select "meta[name=turbo-visit-control][content=reload]"

    start_payment
    ["/", "/activitats/castanyada-2126", booking_path(secret: Booking.sole.secret), payment_check_path].each do |path|
      get path
      assert_response :success, path
      assert_no_match(/stripe/i, response.headers["Content-Security-Policy"], path)
      assert_match(/script-src 'self' 'unsafe-inline' https:\/\/challenges.cloudflare.com/, response.headers["Content-Security-Policy"], path)
      assert_select "body[data-turbo=false]", 0 unless path == payment_check_path
    end
  end

  test "whoever is not signed in can pay for a child whose name they wrote" do
    @activity.update! asks: %w[photos children allergies]
    booking = ready_to_pay(people: [{category: "adult", name: "Quim Prova"}, {category: "minor", name: "Nil Prova", age: 9, allergies: "Nous"}])
    get payment_door_path(secret: booking.generate_token_for(:paying))
    assert_no_difference -> { AccessRecord.count } do
      start_payment booking:
    end
    assert_response :success
    assert_equal [true] * 3, [booking, *booking.attendees].map { it.reload.test_data }
  end

  test "each start of a payment is guarded, and answers what the browser needs to pay it" do
    send_answers
    choose_online
    protect_from_forgery do
      post_guarded payment_path, {way: "card"}
      assert_response :unprocessable_content
    end

    start_payment answer: nil
    assert_equal [422, I18n.t("open.spam_guard.refused", locale: :ca)], [status, response.parsed_body["problem"]]
    start_payment origin: "https://elsewhere.example.com"
    assert_response :unprocessable_content
    assert_empty Payment.all

    start_payment
    assert_response :success
    assert_equal Payment.sole.stripe_id + "_secret", response.parsed_body["client_secret"]
    door = URI(response.parsed_body["return_url"])
    assert_equal payment_door_path, door.path
    assert_no_match(/#{Regexp.escape Booking.sole.secret}/, door.to_s)
  end

  test "one booking tries fifteen times in an hour" do
    send_answers
    choose_online
    with_rate_limits do
      travel_to Time.current.beginning_of_hour
      15.times do
        start_payment place: "192.0.2.#{it}"
        assert_response :success
      end
      start_payment place: "192.0.2.99"
      assert_equal [429, I18n.t("open.too_many_tries", locale: :ca)], [status, response.parsed_body["problem"]]
    end
  end

  test "whoever comes back from PayPay in another browser waits there until Stripe has told, and then sees the booking" do
    send_answers
    choose_online
    start_payment "paypay"
    door = URI(response.parsed_body["return_url"]).request_uri

    reset!
    get "#{door}&redirect_status=succeeded"
    assert_redirected_to payment_check_path
    follow_redirect!
    assert_select "h1", "S'està comprovant el pagament"
    assert_select "meta[http-equiv=refresh]"
    assert_equal "held", Booking.sole.state

    stripe_says "payment_intent.succeeded", Payment.sole
    get payment_check_path
    assert_select "h1", "Inscripció confirmada"
    assert_select "meta[http-equiv=refresh]", 0

    reset!
    get "#{door}&redirect_status=failed"
    follow_redirect!
    assert_redirected_to payment_check_path
  end

  test "whoever has only the address that Stripe gets never reaches the link of the booking" do
    booking = ready_to_pay
    get payment_door_path(secret: booking.generate_token_for(:paying))
    [new_payment_path, payment_check_path, leave_payment_path].each do |path|
      get path
      assert_not_includes response.body + response.location.to_s, "secret=", path
    end

    travel 31.minutes
    look_for_unfinished_work
    get new_payment_path
    assert_redirected_to payment_check_path
    follow_redirect!
    assert_select "h1", I18n.t("open.bookings.show.titles.lapsed", locale: :ca)
  end

  test "a window that is still open for another booking pays nothing" do
    first, second = ready_to_pay, ready_to_pay(adults: 2)
    [first, second].each { get payment_door_path(secret: it.generate_token_for(:paying)) }

    start_payment booking: first
    assert_equal [422, I18n.t("open.payments.create.another_payment", locale: :ca)], [status, response.parsed_body["problem"]]
    start_payment booking: second, seen: first.total
    assert_response :unprocessable_content
    assert_empty Payment.all

    get new_payment_path
    assert_select "form input[name=payable][value='#{second.id}']"
    assert_select "form input[name=seen][value='#{second.total}']"
    start_payment booking: second
    assert_equal second, Payment.sole.payable
  end

  test "a window that is still open once it was paid says so, and asks for no more money" do
    booking = ready_to_pay
    get payment_door_path(secret: booking.generate_token_for(:paying))
    start_payment(booking:)
    stripe_says "payment_intent.succeeded", Payment.sole
    start_payment(booking: booking.reload)
    assert_equal [200, {"paid" => true, "done_url" => payment_check_path}], [status, response.parsed_body]
    assert_equal 1, Payment.count
  end

  test "the page to pay holds neither the link of the booking nor who it is, and its way back leads there" do
    send_answers
    choose_online
    booking = Booking.sole
    ["secret=", booking.secret, booking.name, booking.email_address].each { assert_not_includes response.body, it }

    get css_select("a[href='#{leave_payment_path}']").sole["href"]
    assert_redirected_to booking_path(secret: Booking.sole.secret)
  end

  test "a payment that failed at PayPay leaves its reason and the form" do
    send_answers
    choose_online
    start_payment "paypay"
    get "#{URI(response.parsed_body["return_url"]).request_uri}&redirect_status=failed"
    follow_redirect!

    assert_select "[role=alert]", I18n.t("open.payments.refusals.general", locale: :ca)
    assert_select "form button[value=paypay]"
  end

  test "the door closes after an hour" do
    door = payment_door_path(secret: ready_to_pay.generate_token_for(:paying))
    travel 61.minutes
    get door

    assert_redirected_to booking_path
  end

  test "whoever has no more time to pay goes back to the booking" do
    send_answers
    choose_online
    travel 31.minutes
    get new_payment_path

    assert_redirected_to booking_path(secret: Booking.sole.secret)
    start_payment
    assert_equal I18n.t("activerecord.errors.models.booking.attributes.base.too_late", locale: :ca), response.parsed_body["problem"]
  end

  test "when Stripe does not answer the person is told that nothing was charged, and can try the same payment again" do
    send_answers
    choose_online
    STRIPE.fail_with ApplicationGateway::Unavailable.new("Stripe: APIConnectionError")
    start_payment
    assert_match(/No s'ha cobrat res/, response.parsed_body["problem"])
    assert_empty Incident.all

    STRIPE.fail_with StripeGateway::Refused.new("Stripe: AuthenticationError 401")
    start_payment
    assert_equal ["stripe"], Incident.unsolved.map(&:kind)

    STRIPE.fail_with nil
    start_payment
    assert_response :success
    assert_empty Incident.unsolved
    assert_equal 1, Payment.count
  end

  test "with several ways, the person chooses, and whoever pays later is confirmed at once" do
    @activity.update! pay_later: %w[cash]
    send_answers
    follow_redirect!
    assert_equal %w[online cash], css_select("input[name=way_to_pay]").pluck("value")
    confirm way_to_pay: "cash"
    assert_equal ["confirmed", "cash"], Booking.sole.values_at(:state, :way_to_pay)
  end

  test "while both parts are off the form offers what is paid later, and nothing of Stripe" do
    only_paid_later
    @activity.update! pay_later: %w[cash transfer]
    send_answers
    follow_redirect!

    assert_equal %w[cash transfer], css_select("input[name=way_to_pay]").pluck("value")
    confirm way_to_pay: "cash"
    assert_equal "confirmed", Booking.sole.state
    assert_empty STRIPE.sent
  end

  test "a part that goes off while somebody is about to pay sends them back" do
    send_answers
    choose_online
    only_paid_later
    get new_payment_path

    assert_redirected_to booking_path(secret: Booking.sole.secret)
  end

  test "the platform's own address sends whoever pays real money to the public one" do
    Rails.configuration.x.site_hosts = %w[www.example.com casal.example.com]
    send_answers
    choose_online
    on_the_server stripe_publishable_key: "pk_live_x", stripe_secret_key: "sk_live_x", stripe_webhook_secret: "whsec_x", turnstile_site_key: "x", turnstile_secret_key: "x" do
      get new_payment_path
    end

    assert_response :see_other
    assert_equal ["casal.example.com", payment_door_path], URI(response.location).then { [it.host, it.path] }
  ensure
    Rails.configuration.x.site_hosts = []
  end

  test "somebody who finds the money given back reads why" do
    booking = paying.payable
    @activity.reload.cancel by: members(:anna)
    stripe_says "payment_intent.succeeded", booking.payments.sole
    get booking_path(secret: booking.secret)

    assert_select "p", I18n.t("open.bookings.show.paid_too_late", locale: :ca)
  end

  test "whoever paid twice reads that they are coming, and that one goes back" do
    booking = paying.payable
    @activity.reload.update! pay_later: %w[cash]
    assert booking.reload.confirm(way_to_pay: "cash")
    booking.attendees.first.update! amount: 2000
    stripe_says "payment_intent.succeeded", booking.payments.sole
    get booking_path(secret: booking.secret)

    assert_select "p", I18n.t("open.bookings.show.paid_twice", locale: :ca)
    assert_equal ["Et tornem un pagament: Castanyada", "Devolució feta: Castanyada"], mails.map(&:subject).last(2)
  end

  test "while the time is over and Stripe has not ended the payment, the page asks to wait and offers no button" do
    booking = paying.payable
    travel 31.minutes
    get booking_path(secret: booking.secret)

    assert_select "main p", I18n.t("open.bookings.show.paying", locale: :ca), 1
    assert_select "main input[type=submit]", 0
  end

  test "a message that Stripe did not sign confirms nothing, and one that it signed does, although nobody is there" do
    payment = paying
    with_keys stripe_webhook_secret: "whsec_x" do
      hook payment, secret: "whsec_other"
      assert_response :unauthorized
      assert_empty WebhookEvent.all
      assert_equal "held", payment.payable.reload.state

      2.times do
        hook payment, secret: "whsec_x"
        assert_response :ok
      end
      carry_out_all
    end

    assert_equal "confirmed", payment.payable.reload.state
    assert_equal 1, mails.size
  end

  test "Stripe tells about a payment that is not ours, and nothing happens" do
    assert_nothing_raised { WebhookEvent.receive source: "stripe", outside_id: "evt_1", payload: {type: "payment_intent.succeeded", data: {object: {id: "pi_9", metadata: {}}}}.to_json }
    carry_out_all

    assert_equal "done", WebhookEvent.sole.state
    assert_empty Incident.all
  end

  private

  def choose_online
    confirm way_to_pay: "online"
    follow_redirect! if response.redirect?
  end

  def start_payment(way = "card", booking: Payable.named(session[:paying]), seen: booking.total, **)
    post_guarded(payment_path, {way:, payable: booking.id, seen:}, **)
  end

  def hook(payment, secret:)
    body = {id: "evt_1", type: "payment_intent.succeeded", created: Time.current.to_i, data: {object: {id: payment.stripe_id, metadata: {payment: payment.id}}}}.to_json
    time = Time.current.to_i
    post "/hooks/stripe", params: body, headers: {"Content-Type" => "application/json", "Stripe-Signature" => "t=#{time},v1=#{OpenSSL::HMAC.hexdigest("SHA256", secret, "#{time}.#{body}")}"}
  end
end
