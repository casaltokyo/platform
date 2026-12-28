require "test_helper"
require "support/donating"
require "support/paying"
require "support/sample_bookings"
require "support/spreadsheet_texts"

class ComparisonTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Donating
  include Paying
  include SampleBookings
  include SpreadsheetTexts

  setup do
    LegalText.write_missing
    sign_in members(:anna)
  end

  test "Stripe is asked only for the days that somebody chose, and equal days are one sentence" do
    get gestio_stripe_comparison_path
    assert_select "input[type=date][name=from][value=?]", Date.current.beginning_of_month.iso8601
    assert_select "#result, [role=alert]", 0
    assert_empty asked(:movements)

    compare
    assert_select "#result", "Aquests dies no hi ha cap pagament ni cap devolució, ni aquí ni a Stripe."
    paid
    compare
    assert_select "#result", "Tot quadra: 1 pagament i cap devolució, amb les comissions, són iguals aquí i a Stripe."
    assert_select "#differences", 0
  end

  test "each difference says what it is, of whom, and both amounts" do
    payment = paid
    STRIPE.movements = [STRIPE.of_payment(payment, id: "txn_1").with(fee: 109), STRIPE.movement(kind: :refund, about: "re_other", amount: -500, fee: 0, at: Time.current)]
    compare

    assert_select "#result", "Hi ha 2 diferències."
    fee, refund = css_select("#differences li").map { it.text.squish }
    assert_match(/La comissió no és la mateixa Persona Prova · .*Castanyada.* #{payment.stripe_id} Aquí:108 ¥ A Stripe:109 ¥/, fee)
    assert_match(/Una devolució que només és a Stripe .* re_other Aquí:no hi és A Stripe:500 ¥/, refund)
  end

  test "days that cannot be compared, and a Stripe that does not answer, are said in words" do
    [{from: "2026-02-01", to: "2026-01-01"}, {from: "2024-01-01", to: "2026-01-01"}, {from: "", to: "2026-01-01"}, {from: ["x"], to: "2026-01-01"}].each do |params|
      get gestio_stripe_comparison_path, params: params
      assert_select "[role=alert]", /Tria un primer dia/
    end
    assert_empty asked(:movements)

    {ApplicationGateway::Unavailable => /no ha respost/, ApplicationGateway::Refused => /no ho ha volgut dir: Stripe: 401/}.each do |error, words|
      STRIPE.fail_with error.new("Stripe: 401")
      compare
      assert_response :success
      assert_select "[role=alert]", words
    end
  end

  test "each list is a file with what happened since, and it is written down who took it" do
    payment = paid
    activities(:chestnuts).update! asks: %w[allergies photos]
    booking = confirmed people: [{category: "adult", name: "=HYPERLINK(1)", allergies: "Cacauets", photos_allowed: true}], name: "=SUM(1)"
    contacts(:elna).subscriptions.delete_all
    contacts(:elna).subscriptions.create!(subject: "general", source: "site").leave "asked"
    contacts(:elna).subscriptions.create!(subject: "general", source: "site")
    get gestio_changes_exports_path
    assert_select "form[data-turbo=false] button[name=list]", 3
    assert_select "#exports", 0

    people = take("sign_ups")
    assert_equal "attachment; filename=\"inscripcions-#{1.hour.ago.to_date}.xlsx\"", response.headers["Content-Disposition"].split("; filename*").first
    row = people.find { it.include? booking.email_address }
    assert_includes row, "Adult (18+): =HYPERLINK(1)"
    assert_includes row, 3_000
    assert_includes row, "=SUM(1)"
    assert_no_match(/Cacauets/, people.to_s)
    assert_equal [["Pagament", "Fet", 3_000, "Targeta", payment.stripe_id]], take("payments").drop(1).map { it.values_at(1, 2, 3, 4, 8) }
    assert_equal [["elna@example.com", "Ho va demanar", "Hi ha tornat, i el rep"]], take("departures").drop(1).map { it.values_at(1, 4, 5) }

    assert_equal [["sign_ups", 2], ["payments", 1], ["departures", 1]].to_set, ChangesExport.all.map { [it.list, it.number] }.to_set
    get gestio_changes_exports_path
    assert_select "#exports li", 3
    assert_select "#exports li", /Anna.*: Inscripcions des del .*, 2 files/
  end

  test "the list of payments has the donations, also one without a name" do
    donated 5_000
    assert_equal [["Donatiu", "donant1@example.com", 5_000]], take("payments").drop(1).map { it.values_at(5, 7, 3) }
    STRIPE.movements = []
    compare
    assert_select "#differences li", /donant1@example\.com · Donatiu/
  end

  test "a refund is a row of its own, with what went back" do
    payment = paid
    payment.return_money "requested", amount: 1_000
    assert_equal [["Pagament", "Fet", 3_000], ["Devolució", "Encara no s'ha fet", -1_000]], take("payments").drop(1).map { it.values_at(1, 2, 3) }
    carry_out_all
    assert_equal ["Devolució", "Fet", -1_000, "Targeta", Refund.sole.stripe_id], take("payments").last.values_at(1, 2, 3, 4, 8)

    STRIPE.movements = [STRIPE.of_payment(payment)]
    compare
    assert_select "#differences li", /Una devolució que només és aquí\s*Persona Prova · Castanyada/
  end

  test "a receipt that was undone, and an offer that was lost, say so" do
    booking = confirmed
    assert booking.money_came(way: "cash", received_at: Time.current, seen: 3_000, by: members(:anna))
    assert booking.payments.sole.undo_receipt
    waiting.update_columns state: "lapsed"

    assert_equal [["Pagament", "Anul·lat: els diners no havien arribat", 3_000]], take("payments").drop(1).map { it.values_at(1, 2, 3) }
    assert_includes take("sign_ups").pluck(1), "Va perdre la plaça oferta"
  end

  test "what was given up says so, without what was taken out" do
    booking = confirmed(adults: 2)
    booking.reload.take_out booking.attendees.first, by: nil
    waiting = waiting().tap { it.update_columns state: "waiting" }
    rows = take("sign_ups").drop(1)
    assert_equal ["Confirmada", "Adult (18+) · 2"], rows.find { it.include? booking.email_address }.values_at(1, 8)
    assert_equal ["En llista d'espera", nil], rows.find { it.include? waiting.email_address }.values_at(1, 11)
  end

  test "whoever left is there with the address that they had then" do
    contact = Contact.for("abans@example.com", name: "Nora Prova", language: "ca")
    contact.subscriptions.create! subject: "general", source: "site"
    assert contact.update(email_address: ""), contact.errors.full_messages.to_s
    assert_empty contact.reload.identities

    assert_equal [["abans@example.com", "Es va treure l'adreça", "No el rep"]], take("departures").drop(1).map { it.values_at(1, 4, 5) }

    assert contact.reload.add_address("ara@example.com")
    contact.reload.subscriptions.create! subject: "general", source: "site"
    assert_equal ["abans@example.com", "No el rep aquí, sinó a ara@example.com"], take("departures").last.values_at(1, 5)
  end

  test "a moment that has not come, or none, gives no file" do
    [1.hour.from_now.iso8601, "", "x"].each do |since|
      post gestio_changes_exports_path, params: {list: "payments", since:}
      assert_response :unprocessable_content
      assert_select "#since-errors [role=alert]"
    end
    post gestio_changes_exports_path, params: {list: "families", since: 1.hour.ago}
    assert_response :unprocessable_content
    assert_equal 0, ChangesExport.count
  end

  test "both are only for members" do
    sign_in identities(:carla)
    [gestio_stripe_comparison_path, gestio_changes_exports_path].each do |path|
      get path
      assert_response :not_found
    end
    post gestio_changes_exports_path, params: {list: "payments", since: 1.hour.ago}
    assert_response :not_found
  end

  private

  def paid = paying.tap { stripe_says "payment_intent.succeeded", it }.reload
  def compare = get(gestio_stripe_comparison_path, params: {from: Date.current, to: Date.current})

  def take(list)
    post gestio_changes_exports_path, params: {list:, since: 1.hour.ago.strftime("%Y-%m-%dT%H:%M")}
    assert_equal SpreadsheetFile::TYPE, response.media_type
    rows_of response.body
  end
end
