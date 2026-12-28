require "test_helper"
require "support/paying"
require "support/sample_bookings"

class RefundsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Paying
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
  end

  test "before the date the page of the booking asks for no reason, and says that the money comes back" do
    booking = paid(adults: 2)
    get booking_path(secret: booking.secret)
    assert_select "#changes"
    assert_select "textarea", 0

    patch booking_change_path, params: {secret: booking.secret, pieces: [booking.attendees.first.id]}
    follow_redirect!
    assert_select "#money-back p", "Et tornem 3.000 ¥. T'avisarem per correu quan estigui fet."
    assert_select "h1", "Inscripció confirmada"

    patch booking_change_path, params: {secret: booking.secret, all: "x", state: "confirmed"}
    carry_out_all
    get booking_path(secret: booking.secret)
    assert_select "h1", "Inscripció cancel·lada"
    assert_select "#money-back p", {text: /\AEt vam tornar 3\.000 ¥ el/, count: 2}
  end

  test "a page from before the date does not cancel after it without saying that the money no longer comes back" do
    booking = paid
    travel_to @activity.starts_at - 4.days
    delete booking_change_path, params: {secret: booking.secret, state: "confirmed"}
    assert_predicate booking.reload, :confirmed?
    patch booking_change_path, params: {secret: booking.secret, all: "x", state: "confirmed"}
    follow_redirect!
    assert_select "[role=alert]", /ha canviat mentrestant/
    assert_select "textarea[name=reason]"
    assert_predicate booking.reload, :confirmed?
  end

  test "a member who has looked at Stripe sends a refund that failed another way" do
    booking = paid
    STRIPE.refuses_refunds = "charge_already_refunded"
    STRIPE.claimed = true
    booking.cancel
    carry_out_all
    get booking_path(secret: booking.secret)
    assert_select "#money-back", /no s'ha pogut fer encara/
    sign_in members(:anna)
    get gestio_refunds_path
    form = css_select("#refunds form").sole
    post form["action"]
    follow_redirect!
    assert_select "[role=status]", /reemborsaments pendents/
    assert_select "#refunds form", 0
    post form["action"]
    follow_redirect!
    assert_select "[role=alert]", /ja no espera/

    reimbursement = booking.contact.pending_reimbursement
    assert reimbursement.pay(seen: reimbursement.mark, paid_by: members(:anna), paid_on: Date.current, payment_method: "transfer")
    get gestio_refunds_path
    assert_select "#refunds li", /Tornat el .+, amb un reemborsament/
  end

  test "after the date it warns, takes the reason in both languages, and a member grants it with one click" do
    {"ca" => ["La data límit per recuperar els diners ja ha passat", "Has demanat que et tornem 3.000 ¥."], "ja" => ["全額返金の締め切りは過ぎています", "3,000円の返金のご希望を受け付けています。"]}.each do |language, (warning, waiting)|
      booking = paid(language:)
      travel_to @activity.starts_at - 4.days
      locale = ("ja" if language == "ja")
      get booking_path(secret: booking.secret, locale:)
      assert_select "section p", /#{warning}/
      assert_select "textarea[name=reason]"
      patch booking_change_path(locale:), params: {secret: booking.secret, all: "x", state: "confirmed", late: "true", reason: "<b>Estic malalta</b>"}
      follow_redirect!
      assert_select "#money-back", /#{waiting}/
      travel_back
    end

    travel_to @activity.starts_at - 4.days
    sign_in members(:anna)
    get gestio_refunds_path
    assert_select "#requests li", 2
    assert_select "#requests li", /<b>Estic malalta<\/b>/
    form = css_select("#requests form").first
    patch form["action"], params: {decision: "all"}
    follow_redirect!
    assert_select "[role=status]", /Fet/
    assert_select "#requests li", 1
    assert_select "#refunds li", /3\.000 ¥/

    patch form["action"], params: {decision: "all"}
    follow_redirect!
    assert_select "[role=alert]", "Aquesta petició ja està contestada."
  end

  test "after a change of the place, it says that everything comes back, and the member has one button" do
    booking = paid
    travel_to @activity.starts_at - 4.days
    @activity.update! starts_at: @activity.starts_at + 1.hour
    get booking_path(secret: booking.secret)
    assert_select "section p", /et tornarem tot el que has pagat/
    assert_select "textarea", 0
    patch booking_change_path, params: {secret: booking.secret, all: "x", state: "confirmed", late: "true"}

    sign_in members(:anna)
    get gestio_refunds_path
    assert_select "#requests li", /El Casal va canviar/
    assert_select "#requests form", 1
  end

  test "a request about a place that may have been given back already says so to the member" do
    sign_in members(:anna)
    booking = paid(adults: 2)
    booking.payments.sole.refund_by_member(by: members(:anna), seen: 6000, amount: 3000, reason: "other", note: "Una persona no ve")
    booking.reload.take_out booking.attendees.first
    get gestio_refunds_path
    assert_select "#requests li", /D'aquest pagament ja s'han tornat 3\.000 ¥/
    assert_select "#requests button[value=nothing]"
  end

  test "a request that has nothing left to give is closed without promising a mail" do
    travel_to @activity.starts_at - 4.days
    sign_in members(:anna)
    booking = paid.tap { it.cancel reason: "No puc" }
    booking.payments.sole.refund_by_member(by: members(:anna), seen: 3000, amount: 3000, reason: "double", note: "Pagat dues vegades")
    get gestio_refunds_path
    form = css_select("#requests form").first
    assert_match(/Tanca la petició/, form.text)
    patch form["action"], params: {decision: "all"}
    follow_redirect!
    assert_select "[role=status]", /no s'ha enviat cap correu/
  end

  test "a member gives a part, or nothing, with the reason" do
    travel_to @activity.starts_at - 4.days
    sign_in members(:anna)
    part, nothing = Array.new(2) { paid(adults: 2).tap { it.cancel reason: "No puc" }.refund_requests.sole }
    patch gestio_refund_request_path(part), params: {decision: "part", amount: "2500", reason: "El menjar"}
    patch gestio_refund_request_path(nothing), params: {decision: "nothing", amount: "", reason: ""}
    follow_redirect!
    assert_select "[role=alert]", "Escriu el motiu. La persona el llegirà."
    patch gestio_refund_request_path(nothing), params: {decision: "nothing", amount: "", reason: "Ja era pagat"}
    assert_equal ["granted", "refused"], [part, nothing].map { it.reload.state }
    assert_equal [2500], Refund.pluck(:amount)

    get booking_path(secret: nothing.booking.secret)
    assert_select "#money-back", /No et podem tornar 6\.000 ¥\.\s+Ja era pagat/
  end

  test "whoever cancels an activity sees who paid, what is missing at Stripe, and gives it all back" do
    paid(name: "Nora Prova", adults: 2)
    sign_in members(:anna)
    STRIPE.available = 1_000
    post gestio_activity_cancellation_path(@activity)
    assert_redirected_to gestio_activity_refunds_path(@activity)
    follow_redirect!
    assert_select "#sums", /Total\s*6\.000 ¥/
    assert_select "[role=status]", /falten 5\.000 ¥/
    assert_select "#list li", /Nora Prova.*Targeta/m

    get gestio_refunds_path
    assert_select "a[href='#{gestio_activity_refunds_path(@activity)}']", /6\.000 ¥/
    get gestio_activity_refunds_path(@activity)
    seen = css_select("input[name=seen]").sole["value"]
    post gestio_activity_refunds_path(@activity), params: {seen: "old"}
    follow_redirect!
    assert_select "[role=alert]", /La llista ha canviat/
    assert_empty Refund.all
    post gestio_activity_refunds_path(@activity), params: {seen:}
    assert_equal [6000], Refund.pluck(:amount)
    post gestio_activity_refunds_path(@activity), params: {seen:}
    assert_equal [6000], Refund.pluck(:amount)
    assert_equal "No queda res per tornar. Les devolucions ja estaven en marxa.", flash[:notice]
    get gestio_activity_refunds_path(@activity)
    assert_select "main", /No hi ha res per tornar/

    delete gestio_activity_cancellation_path(@activity)
    follow_redirect!
    assert_select "[role=alert]", /Ja s'han tornat diners/
  end

  test "the list opens also when Stripe does not answer" do
    paid
    @activity.reload.cancel by: members(:anna)
    sign_in members(:anna)
    STRIPE.fail_with ApplicationGateway::Unavailable.new("Stripe: APIConnectionError")
    get gestio_activity_refunds_path(@activity)
    assert_select "[role=status]", /no se sap quants diners/
    assert_select "input[name=seen]"
  end

  test "a member gives back a part of a payment, and the form keeps what was typed" do
    booking = paid(adults: 2)
    payment = booking.payments.sole
    sign_in members(:anna)
    get gestio_payments_path
    get css_select("#received a[href$='devolucio/new']").sole["href"]
    assert_select "input[name=seen][value='6000']"
    post gestio_payment_refund_path(payment), params: {seen: 6000, refund: {amount: "9000", reason: "faulty", note: "El kit"}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /6\.?000/
    assert_select "textarea", "El kit"
    assert_select "input[name=seen][value='6000']"
    post gestio_payment_refund_path(payment), params: {seen: 6000, refund: {amount: "1500", reason: "faulty", note: "El kit"}}
    follow_redirect!
    assert_select "#refunds li", /1\.500/
    assert_select "#refunds li", /Un producte amb problemes · Anna Prova · El kit/
    get gestio_payments_path
    assert_select "#received li", /S'han tornat 1\.500 ¥/
  end

  test "a member who was late to give back a part sees what is left, and can send that" do
    payment = paid(adults: 2).payments.sole
    sign_in members(:anna)
    payment.return_money("other", amount: 2000, note: "Una altra persona del Casal", by: members(:anna))
    post gestio_payment_refund_path(payment), params: {seen: 6000, refund: {amount: "6000", reason: "faulty", note: "El kit"}}
    assert_response :unprocessable_content
    assert_select "input[name=seen][value='4000']"
    assert_select "input[type=number][max='4000']"

    post gestio_payment_refund_path(payment), params: {seen: 4000, refund: {amount: "5000", reason: "faulty", note: "El kit"}}
    assert_select "[role=alert]", /4\.?000/
    assert_difference -> { payment.reload.left }, -4000 do
      post gestio_payment_refund_path(payment), params: {seen: 4000, refund: {amount: "4000", reason: "faulty", note: "El kit"}}
    end
  end

  test "whoever has a right to all of it can hear no only about money that was noted by hand" do
    sign_in members(:anna)
    by_card = paid
    in_cash = confirmed.tap { |booking| booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna)) }.reload
    travel_to @activity.starts_at - 4.days
    sign_in members(:anna)
    [by_card, in_cash].each { |booking| booking.reload.cancel(reason: "No puc") }
    RefundRequest.update_all moved: true
    get gestio_refunds_path

    assert_select "#requests li", 2
    assert_select "##{ActionView::RecordIdentifier.dom_id by_card.refund_requests.sole} button[value]", 0
    assert_select "##{ActionView::RecordIdentifier.dom_id in_cash.refund_requests.sole}" do
      assert_select "button[value=nothing]", 1
      assert_select "button[value=part], input[type=number]", 0
    end
  end

  test "a refund in cash is among the reimbursements of the person" do
    booking = confirmed
    booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna))
    booking.cancel
    sign_in members(:anna)
    get gestio_reimbursement_path(booking.contact.pending_reimbursement)
    assert_select "li", /Devolució d'una inscripció\s+Castanyada/
    get booking_path(secret: booking.secret)
    assert_select "#money-back p", "T'hem de tornar 3.000 ¥. Mira el correu que t'hem enviat."
  end

  test "a refund for Square is among the tasks, which lead to it" do
    booking = confirmed
    sign_in members(:anna)
    post gestio_payments_path, params: {booking_id: booking.id, way: "square", received_at: Date.current, seen: booking.total}
    get new_gestio_payment_refund_path(booking.reload.payments.sole)
    assert_select "form p", /cobrar amb Square/
    booking.cancel
    get gestio_tasks_path(de: "tothom")
    assert_select "main li", /Retorna 3\.000 ¥ a Square/
    get css_select("main li a[href*=devolucions]").sole["href"]
    assert_select "#refunds li", /Pendent de fer a Square/
    post css_select("#refunds form").sole["action"]
    follow_redirect!
    assert_select "#refunds li", /als reemborsaments/
  end

  test "what a member writes about a refund stays out of the log" do
    booking = paid
    sign_in members(:anna)
    log = everything_logged { post gestio_payment_refund_path(booking.payments.sole), params: {seen: 3000, refund: {amount: "1", reason: "faulty", note: "Nora Inventada"}} }
    assert_match(/Started POST/, log)
    assert_no_match(/Inventada/, log)
  end

  private

  def everything_logged
    log = StringIO.new
    listener = ActiveSupport::Logger.new(log)
    Rails.logger.broadcast_to listener
    yield
    log.string
  ensure
    Rails.logger.stop_broadcasting_to listener
  end

  def paid(...)
    payment = paying(...)
    stripe_says "payment_intent.succeeded", payment
    payment.payable.reload
  end
end
