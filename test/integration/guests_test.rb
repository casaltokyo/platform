require "test_helper"
require "support/paying"
require "support/query_count"
require "support/sample_bookings"
require "support/signing_up"
require "zip"

class GuestsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Paying
  include QueryCount
  include SampleBookings
  include SigningUp

  setup do
    LegalText.write_missing
    only_paid_later
    @activity = activities(:chestnuts)
    @activity.update! asks: %w[allergies photos], pay_later: %w[cash]
    @list = gestio_activity_guest_list_path(@activity)
    sign_in members(:anna)
  end

  test "the list shows each person with the age, the payment, the allergies and the photos" do
    confirmed name: "Nora Prova", people: [{category: "adult", name: "Nora Prova", photos_allowed: true}, {category: "minor", name: "Pau Inventat", allergies: "Cacauets", photos_allowed: false}]
    get @list

    assert_select "#numbers", /2 persones · Adult \(18\+\): 1 · Menor \(6-17\): 1/
    assert_select "#owed", /1 inscripció \(4\.500 ¥\)/
    assert_select "#guests > li", 1
    assert_select "#guests ul li", /Nora Prova.*Fotos, sí/m
    assert_select "#guests ul li", /Pau Inventat.*Sense fotos.*Al·lèrgies: Cacauets/m
    assert_select "#guests", /Pendent \(Efectiu\)/
    assert_select "nav a[aria-current=page]", "Assistents"
  end

  test "money that is given at the door is written down in the list, and the list comes back" do
    confirmed people: [{category: "adult", name: "Nora Prova"}]
    get @list
    form = css_select("#guests form[action='#{gestio_payments_path}']").sole
    post form["action"], params: {**hidden_in(form), way: "cash", received_at: Date.current.to_s}
    assert_redirected_to @list
    follow_redirect!
    assert_select "#owed", 0
    assert_select "#guests", /Pagat \(Efectiu\)/
  end

  test "a list of 100 people asks no more of the database than one of ten" do
    @activity.update! places: 200
    @in_line = 0
    @many_codes = Array.new(90) { TicketCode.create!(activity: @activity, code: "CODI-#{it}", price: 0, uses: 9, added_by: members(:anna)) }
    sign_up_many 10
    wait_many 2
    few = queries { get @list }
    sign_up_many 90
    wait_many 8
    many = queries { get @list }

    assert_select "#guests > li", 100
    assert_equal few, many
    assert_operator many, :<, 40
  end

  test "the file leaves out the allergies unless the box is ticked, and the page says who took it" do
    confirmed people: [{category: "adult", name: "Nora Prova", allergies: "Cacauets"}]
    get @list
    form = css_select("#export form").sole
    assert_equal "false", form["data-turbo"]
    assert_equal ["1", nil], form.at_css("input[type=checkbox][name=allergies]").then { [it["value"], it["checked"]] }

    post form["action"]
    assert_equal GuestList::Spreadsheet::TYPE, response.media_type
    assert_match(/filename="llista-castanyada-#{Date.current}\.xlsx"/, response.headers["Content-Disposition"])
    assert_equal [[members(:anna), 1, false]], GuestExport.all.map { [it.member, it.people, it.with_allergies] }
    assert_no_match(/Cacauets/, texts_of(response.body))

    post form["action"], params: {allergies: "1"}
    assert_match(/Cacauets/, texts_of(response.body))
    get @list
    assert_equal ["1 persona, amb al·lèrgies", "1 persona"], css_select("#export li").map { it.text[/1 persona.*/] }
  end

  test "the list and the file are only for members" do
    sign_in identities(:carla)
    get @list
    assert_response :not_found
    post gestio_activity_guest_export_path(@activity), params: {allergies: "1"}
    assert_response :not_found
    assert_empty GuestExport.all
  end

  test "a member adds a family that has paid with Square" do
    get new_gestio_activity_guest_path(@activity)
    get new_gestio_activity_guest_path(@activity), params: {places: {adult: 1, infant: 1}, products: {rates(:chestnuts_apron).id => 1}}
    form = css_select("form[action='#{gestio_activity_guests_path(@activity)}']").sole
    people = answers_in_the_form([{name: "Nora Prova", photos_allowed: "false"}, {name: "Pau Inventat", photos_allowed: ""}])
    sent = {**hidden_in(form).reject { |name, _| name.include?("attendees_attributes") }, "booking[name]" => "Nora Prova", "booking[language]" => "ja", :way => "square", :received_at => Date.current.to_s}
    2.times { post form["action"], params: URI.encode_www_form(sent) + "&" + {booking: {attendees_attributes: people}}.to_query }

    booking = @activity.bookings.sole
    assert_equal ["ja", 4200, members(:anna), {places: {"adult" => 1, "infant" => 1}, products: {rates(:chestnuts_apron).id => 1}}], [booking.language, booking.total, booking.added_by, booking.numbers]
    get @list
    assert_select "#guests", /Pagat \(Square\).*Apuntat per Anna Prova/m
    get gestio_activity_other_incomes_path(@activity)
    assert_select "#income", /Inscripcions.*4\.200 ¥/m
    assert_select "#by-way", "Square: 4.200 ¥"
  end

  test "a product or a price that changes between the two steps is read again before anybody is added" do
    path = new_gestio_activity_guest_path(@activity)
    asked = {places: {adult: 1}, products: {rates(:chestnuts_apron).id => 2}}
    get path, params: asked
    form = css_select("form[action='#{gestio_activity_guests_path(@activity)}']").sole
    sent = {**hidden_in(form).reject { |name, _| name.include?("attendees_attributes") }, "booking[name]" => "Nora Prova", "booking[language]" => "ca", "way" => "cash", "received_at" => Date.current.to_s}
    assert_equal "5400", sent["seen"]

    rates(:chestnuts_apron).update! stock: 1
    post form["action"], params: URI.encode_www_form(sent)
    assert_select "[role=alert]", /ja no es pot demanar/
    assert_select "input[name=seen][value='4200']"

    rates(:chestnuts_apron).update! stock: 10, price: 1500
    post form["action"], params: URI.encode_www_form(sent)
    assert_select "[role=alert]", /L'import ha canviat/
    assert_select "input[name=seen][value='6000']"
    assert_empty @activity.bookings
  end

  test "whoever adds somebody reads that others wait, once the sign-up is closed" do
    @activity.update! places: 1, sign_up_closes_at: 1.hour.from_now
    confirmed people: [{category: "adult", name: "Nora Prova"}]
    waiting people: [{category: "adult", name: "Zoè Prova"}]
    get new_gestio_activity_guest_path(@activity)
    assert_select "#in-line", 0
    travel 2.hours
    get new_gestio_activity_guest_path(@activity)
    assert_select "#in-line", /llista d'espera/
  end

  test "what is wrong in the form of a member says why and keeps what was typed" do
    get new_gestio_activity_guest_path(@activity), params: {places: {adult: 0}}
    assert_select "[role=alert]", /Digues quantes persones/

    post gestio_activity_guests_path(@activity), params: {places: {adult: 1}, way: "cash", received_at: "", booking: {name: "Nora Prova", language: "ca", email_address: "nora"}}
    assert_response :unprocessable_content
    assert_select "[role=alert] li", /Correu electrònic/
    assert_select "input[name='booking[name]'][value='Nora Prova']"
    assert_select "input[name=way][value=cash][checked]"
  end

  test "a day of payment that is missing does not turn a child into one who refuses photos" do
    get new_gestio_activity_guest_path(@activity), params: {places: {adult: 1, infant: 1}}
    form = css_select("form[action='#{gestio_activity_guests_path(@activity)}']").sole
    people = answers_in_the_form([{name: "Nora Prova", photos_allowed: ""}, {name: "Pau Inventat", photos_allowed: ""}])
    sent = {**hidden_in(form).reject { |name, _| name.include?("attendees_attributes") }, "booking[name]" => "Nora Prova", "booking[language]" => "ca", :way => "cash", :received_at => ""}
    post form["action"], params: URI.encode_www_form(sent) + "&" + {booking: {attendees_attributes: people}}.to_query
    assert_response :unprocessable_content
    assert_select "input[type=checkbox][name*=photos_allowed]", 2
    assert_select "input[type=checkbox][name*=photos_allowed][checked]", 0
  end

  test "a code stays in the form when there is nothing to pay any more" do
    @activity.ticket_codes.create! price: 0, uses: 1, code: "voluntaris", added_by: members(:anna)
    get FORM, params: {places: {adult: 1}}
    @activity.rates.each { it.update_columns price: 0 }
    send_answers people: [{name: "Nora Prova"}], code: "voluntaris"
    assert_response :unprocessable_content
    assert_select "input[name='booking[code]'][value=voluntaris]"
  end

  test "a member leaves somebody without having to pay, and cancels somebody" do
    first, second = %w[Nora Zoè].map { confirmed name: "#{it} Prova", people: [{category: "adult", name: "#{it} Prova"}] }
    get @list
    post_button "##{dom_id first} form[action$='/gratis']"
    follow_redirect!
    assert_select "##{dom_id first}", /Gratis/

    post_button "##{dom_id second} form[action='#{gestio_booking_path(second)}']"
    follow_redirect!
    assert_select "[role=status]", /Inscripció cancel·lada: Zoè Prova/
    assert_equal ["cancelled", members(:anna)], second.reload.then { [it.state, it.cancelled_by] }
  end

  test "the list and the income say how much came when it is not the total, and what somebody who cancelled left" do
    more, late = %w[Nora Zoè].map { confirmed name: "#{it} Prova", people: [{category: "adult", name: "#{it} Prova"}] }
    get @list
    form = css_select("##{dom_id more} form[action='#{gestio_payments_path}']").sole
    post form["action"], params: {**hidden_in(form), way: "cash", received_at: Date.current.to_s, amount: 5000}
    assert_redirected_to @list
    travel_to @activity.starts_at - 2.days
    assert late.reload.cancel
    assert late.money_came way: "transfer", received_at: Date.current, seen: 0, amount: 3000, by: members(:anna)

    sign_in members(:anna)
    get @list
    assert_select "#guests > li", 1
    assert_select "##{dom_id more}", /3\.000 ¥.*Pagat \(Efectiu\)\. Han arribat 5\.000 ¥/m
    get gestio_activity_other_incomes_path(@activity)
    assert_select "#income", /Inscripcions.*8\.000 ¥/m
    assert_select "#of-cancelled", /inclouen 3\.000 ¥/
  end

  test "a page that is older than the money cancels nothing" do
    booking = confirmed people: [{category: "adult", name: "Nora Prova"}]
    get @list
    booking.money_came way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna)
    post_button "#guests form[action='#{gestio_booking_path(booking)}']"
    assert_equal ["confirmed", []], [booking.reload.state, Refund.all.to_a]
  end

  test "a member types in what a stall sold, and deletes a mistake" do
    path = gestio_activity_other_incomes_path(@activity)
    assert_no_difference("GrantYear.count") { get path }
    assert_select "main", /no és dins de cap curs de subvenció/
    post path, params: {other_income: {description: "Parada", amount: 0, way: "square", received_on: Date.current.to_s}}
    assert_response :unprocessable_content
    post gestio_activity_ticket_codes_path(@activity), params: {ticket_code: {price: 0, uses: 0, code: "PARADA"}}
    assert_response :unprocessable_content
    assert_select "input[name='ticket_code[code]'][value=PARADA]"
    post path, params: {other_income: {description: "Parada", amount: 283_500, way: "square", received_on: Date.current.to_s}}
    follow_redirect!
    assert_select "#income", /Total.*283\.500 ¥/m
    delete css_select("#others form").sole["action"]
    assert_empty OtherIncome.all
  end

  test "a member makes a code, a volunteer signs up with it for nothing, and the list says so" do
    post gestio_activity_ticket_codes_path(@activity), params: {ticket_code: {price: 0, uses: 1, code: "voluntaris", note: "Parada"}}
    follow_redirect!
    assert_select "#codes li", /VOLUNTARIS.*Entrada gratuïta · fet servir 0 de 1.*Parada/m

    send_answers people: [{name: "Nora Prova"}], code: "voluntaris"
    follow_redirect!
    assert_select "dt", "Codi"
    assert_select "input[type=submit][value='Confirma la inscripció']"
    confirm
    assert_equal ["confirmed", 0], Booking.sole.then { [it.state, it.total] }

    send_answers people: [{name: "Zoè Prova"}], code: "voluntaris", email_address: "zoe@example.com"
    assert_response :unprocessable_content
    assert_select "[role=alert]", /ja s'ha fet servir totes les vegades/
    assert_select "input[name='booking[code]'][value=voluntaris]"

    get gestio_activity_ticket_codes_path(@activity)
    delete css_select("#codes form").sole["action"]
    follow_redirect!
    assert_select "#codes", /retirat/
    get FORM, params: {places: {adult: 1}}
    assert_select "input[name='booking[name]']", 1
    assert_select "input[name='booking[code]']", 0
  end

  private

  def dom_id(record) = ActionView::RecordIdentifier.dom_id(record)
  def hidden_in(form) = form.css("input[type=hidden]").to_h { [it["name"], it["value"].to_s] }

  def post_button(selector)
    form = css_select(selector).sole
    post form["action"], params: hidden_in(form)
  end

  def sign_up_many(number)
    number.times do |index|
      booking = Booking.create!(activity: @activity, name: "Persona #{index} Prova", email_address: "p#{index}@example.com", language: "ca", state: "confirmed", confirmed_at: Time.current, way_to_pay: "cash",
        added_by: members(:anna), contact: Contact.create!(name: "Persona #{index} Prova"), attendees_attributes: [{category: "adult", ticket_code: @many_codes[index], name: "Persona #{index} Prova", amount: 3000, allergies: "Cacauets"}], products_attributes: [{rate: rates(:chestnuts_apron), amount: 1200}])
      Payment.create!(payable: booking, amount: 4200, accepts: [], way: "cash", status: "succeeded", state: "done", received_at: Time.current, received_by: members(:anna))
    end
  end

  def wait_many(number)
    number.times do
      Booking.create!(activity: @activity, name: "Espera Prova", email_address: "e#{@in_line += 1}@example.com", language: "ca", state: "waiting", waiting_since: Time.current,
        attendees_attributes: [{category: "adult"}], products_attributes: [{rate: Rate.create!(activity: @activity, category: "product", name_ca: "Prova #{@in_line}", name_ja: "テスト#{@in_line}", price: 100)}])
    end
  end

  def texts_of(file) = Zip::File.open_buffer(StringIO.new(file)).read("xl/sharedStrings.xml").force_encoding("UTF-8")
end
