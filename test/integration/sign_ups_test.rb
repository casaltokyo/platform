require "test_helper"
require "support/forgery_protection"
require "support/rate_limits"
require "support/sample_bookings"
require "support/signing_up"

class SignUpsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include ForgeryProtection
  include RateLimits
  include SampleBookings
  include SigningUp

  setup do
    LegalText.write_missing
    only_paid_later
    @activity = activities(:chestnuts)
  end

  test "the first step begins with one adult, and says no number while there are many places" do
    held adults: 3
    get "/activitats/castanyada-2126/inscripcio"

    assert_select "main p", {text: /\d/, count: 0}
    assert_select "form[method=get][action='#{FORM}'][data-turbo-frame=_top]"
    assert_select "select[name='places[adult]'] option[selected]", "1"
    assert_select "select[name='places[minor]'] option[selected]", 0
    assert_select "select[name='places[adult]'] option", 11
  end

  test "the first step says no number where places are not counted, or only products are sold" do
    [-> { @activity.update! places: nil }, -> { only_aprons_few_left }].each do |change|
      change.call
      get "/activitats/castanyada-2126/inscripcio"
      assert_select "select[name^='places['], select[name^='products[']"
      assert_select "main p", {text: /Queden|Queda/, count: 0}
    end
  end

  test "somebody signs up in each language, with the six things that the law wants on the last screen" do
    {"ca" => ["Adult (18+) × 2: 6.000 ¥", "Total, impostos inclosos", "7.200 ¥", "Confirma la inscripció (7.200 ¥ a pagar)", "29 d'octubre de 2126, 23:59", /Fins al 25 d'octubre de 2126, 16:00 pots cancel·lar/],
     "ja" => ["大人（18歳以上） × 2: 6,000円", "合計金額（税込）", "7,200円", "お申し込みを確定する（お支払い額 7,200円）", "2126年10月29日 23:59", /2126年10月25日 16:00までは/]}.each do |language, (people, total, amount, button, closing, rule)|
      send_answers places: {adult: 2}, products: {rates(:chestnuts_apron).id => 1}, language:, email_address: "nora-#{language}@example.com"
      follow_redirect!
      assert_select "dd", people
      assert_select "dt", total
      assert_select "dd", /\A#{amount}\z/
      assert_select "dd", /Efectiu|現金/
      assert_select "dd", {text: /número de compte|振込先/, count: 0}
      assert_select "dd", closing
      assert_select "dd", rule
      assert_select "dd", (language == "ca") ? "Un cop lliurats, no acceptem devolucions per canvi d'opinió. Si el producte té algun problema, escriu-nos i te'l canviem o et tornem els diners." : /返品はお受けしていません/
      assert_select "input[type=submit][value='#{button}']"
      assert_equal "held", booked.state

      confirm
      assert_equal ["confirmed", language, "cash", 7200], [booked.state, booked.language, booked.way_to_pay, booked.total]
      assert_equal [language, "nora-#{language}@example.com"], [booked.contact.language, booked.contact.email_address]
      assert_select "h1", {"ca" => "Inscripció confirmada", "ja" => "お申し込み確定済み"}[language]
    end
  end

  test "what is free shows neither money nor the sentence about the confirmation by mail" do
    make_free
    get FORM, params: {places: {adult: 1}}
    assert_select "#consent-text > div", 1
    send_answers
    follow_redirect!

    assert_equal ["A nom de", "Què demanes", "Dia i hora", "Data límit d'inscripció", "Cancel·lació"], css_select("dt").map(&:text)
    assert_select "input[type=submit][value='Confirma la inscripció']"
    confirm
    assert_equal %w[data_abroad], consents_of("nora@example.com")
  end

  test "whoever accepted the policy for something free is asked for the mail when paying, and only for that when signed in" do
    make_free
    sign_in Contact.for("nora@example.com", name: "Nora Prova").identity
    sign_up
    @activity.reload.rates.first.update! price: 3000

    get FORM, params: {places: {adult: 1}}
    assert_select "#consent-text > div", 1
    assert_select "#consent-text", /confirmació per correu/
    assert_select "input[name='booking[name]'][value='Nora Prova']"
    sign_up
    assert_equal %w[confirmation_by_email data_abroad], consents_of("nora@example.com")
    get FORM, params: {places: {adult: 1}}
    assert_select "form"
    assert_select "#consent", 0
  end

  test "what somebody accepts after typing an address does not count for its owner" do
    sign_up
    sign_in Identity.find_by!(email_address: "nora@example.com")
    get FORM, params: {places: {adult: 1}}

    assert_select "#consent-text > div", 2
  end

  test "too many changes of one booking are refused, because each one sends a mail" do
    booking = confirmed(adults: 12, activity: @activity)
    with_rate_limits do
      booking.attendees.first(11).each { patch booking_change_path, params: {secret: booking.secret, pieces: [it.id]} }
    end

    follow_redirect!
    assert_select "[role=alert]", I18n.t("open.too_many_tries", locale: :ca)
    assert_equal 2, booking.reload.pieces.size
  end

  test "with the box empty nothing is stored, and with it ticked the editions are" do
    before = Contact.count
    send_answers consent: ""
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Marca la casella de la política de privacitat/
    assert_select "input[name='booking[email_address]'][value='nora@example.com']"
    assert_equal [0, 0, before], [Booking.count, Consent.count, Contact.count]

    send_answers
    assert_equal [editions(:data_abroad_ca), editions(:confirmation_by_email_ca)].sort_by(&:id), booked.contact.consents.map(&:edition).sort_by(&:id)
    assert_equal [editions(:privacy_ca), nil], booked.contact.consents.map(&:policy_edition).sort_by { it ? 0 : 1 }
  end

  test "the lines of the bank account stay apart in the mail without HTML" do
    @activity.update! pay_later: %w[transfer]
    account = legal_texts(:bank_account)
    account.save_draft "ca", seen: account.newest_edition("ca").mark, by: nil, title: "Compte", blocks: [{kind: "text", body: "<p>Banc Prova &amp; Fills, sucursal 000</p><p>0000000<br>Titular Prova</p>"}]
    assert account.newest_edition("ca").publish(by: nil)
    sign_up
    deliver_mail

    assert_match(/^Banc Prova & Fills, sucursal 000\s+^0000000\r?\nTitular Prova\r?$/, mails.last.text_part.body.decoded)
  end

  test "the details that are sent after a text was withdrawn are refused" do
    get FORM, params: {places: {adult: 1}}
    consent = css_select("input[name=consent]").sole["value"]
    editions(:contact_phone_ca, :contact_phone_ja).each { it.update_columns state: "archived" }
    post_guarded FORM, {places: {adult: 1}, consent:, booking: {name: "Nora Prova", email_address: "nora@example.com"}}

    assert_redirected_to "/activitats/castanyada-2126/inscripcio"
    assert_empty Booking.all
  end

  test "a form that stayed open since Thursday is refused after the sign-up has closed" do
    get FORM, params: {places: {adult: 1}}
    consent = css_select("input[name=consent]").sole["value"]
    travel_to @activity.sign_up_closes_at + 1.minute
    post_guarded FORM, {places: {adult: 1}, consent:, booking: {name: "Nora Prova", email_address: "nora@example.com"}}

    assert_redirected_to "/activitats/castanyada-2126/inscripcio"
    follow_redirect!
    assert_select "[role=alert]", "Ara mateix la inscripció no està oberta."
    assert_select "main p", "La inscripció està tancada."
    assert_select "main form", 0
    assert_empty Booking.all
  end

  test "whoever comes second for the last place is offered the list, with what was written, and gets there" do
    @activity.update! places: 1
    get FORM, params: {places: {adult: 1}}
    assert_select "input[name=wait]", 0
    held
    send_answers
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Ja no queden prou places/
    assert_select "input[name='booking[name]'][value='Nora Prova']"
    assert_select "input[type=submit][value=\"Apunta'm a la llista d'espera\"]"
    assert_select "input[name=wait][value='1']"

    send_answers wait: 1
    follow_redirect!
    assert_select "h1", "Ets a la llista d'espera"
    deliver_mail
    assert_equal ["Llista d'espera: Castanyada"], mails.map(&:subject)
  end

  test "whoever asks for the list when there is place gets the half hour of the form, and no offer of a day" do
    send_answers wait: 1
    assert_equal ["held", nil], [booked.state, booked.offer_ends_at]
    assert_empty booked.messages
  end

  test "a place that becomes free is offered by mail for a day, and one press takes it" do
    @activity.update! places: 1
    first = confirmed
    send_answers wait: 1, language: "ja"
    deliver_mail
    assert first.cancel
    deliver_mail
    offer = mails.find { it.to == ["nora@example.com"] && it.subject.start_with?("空きのお知らせ") }
    assert_match(/それまでに確定されない場合は、次の方にご案内します。/, offer.text_part.body.decoded)

    get link_of(offer)
    assert_select "h1", "空きが出ました"
    assert_equal "offered", booked.state
    confirm
    assert_equal "confirmed", booked.state
    deliver_mail
    assert_equal "お申し込み確定のお知らせ：栗祭り".split("：").first, mails.last.subject.split("：").first
  end

  test "an offer that is not wanted goes to the next, and one that ended cannot be taken" do
    @activity.update! places: 1
    first = confirmed
    send_answers wait: 1
    waiting
    first.cancel
    get booking_path(secret: booked.secret)
    assert_select "form[action='/la-meva-inscripcio/canvis'] button", "No les vull"
    delete booking_change_path, params: {secret: booked.secret, state: "offered"}
    assert_equal ["cancelled", "offered"], [booked.state, Booking.order(:created_at).last.state]

    late = Booking.offered.sole
    travel 25.hours
    post booking_confirmation_path, params: {secret: late.secret, seen: 3000, way_to_pay: "cash"}
    follow_redirect!
    assert_select "[role=alert]", "S'ha acabat el termini per acceptar les places."
  end

  test "a price that changed since the page of the offer was read is shown before anybody accepts it" do
    @activity.update! places: 1
    first = confirmed
    send_answers wait: 1
    first.cancel
    get booking_path(secret: booked.secret)
    assert_select "dd", "Adult (18+) × 1: 3.000 ¥"
    rates(:chestnuts_adult).update! price: 4000
    confirm

    assert_select "[role=alert]", "L'import ha canviat. Mira'l abans de confirmar."
    assert_select "dd", "Adult (18+) × 1: 4.000 ¥"
    assert_select "input[type=submit][value='Confirma la inscripció (4.000 ¥ a pagar)']"
    confirm
    assert_equal ["confirmed", 4000], [booked.state, booked.total]
  end

  test "whoever goes back finds the answers, and sending them again changes the places instead of taking more" do
    @activity.update! asks: %w[allergies children language phone photos], places: 3
    answers = {phone: "090-0000-0000", people: [{name: "Nora Prova", allergies: "Cacauets", photos_allowed: "false"}, {name: "Quim", age: "8", photos_allowed: "true"}]}
    send_answers(places: {adult: 1, minor: 1}, **answers)
    first = booked
    first.update! language: "ja"
    follow_redirect!
    get css_select("a:contains('Canvia les dades')").sole["href"]
    {"name" => "Nora Prova", "phone" => "090-0000-0000", "attendees_attributes][0][allergies" => "Cacauets", "attendees_attributes][1][name" => "Quim"}.each { |field, value| assert_select "input[name='booking[#{field}]'][value='#{value}']" }
    assert_select "select[name='booking[attendees_attributes][1][age]'] option[selected]", "8"
    assert_select "select[name='booking[language]'] option[selected]", "日本語"
    assert_select "input[name='booking[attendees_attributes][0][photos_allowed]'][value=false][checked]"
    assert_select "input[name=wait]", 0

    send_answers(places: {adult: 2, minor: 1}, **answers, people: [answers[:people].first, {name: "Joana"}, answers[:people].last])
    assert_response :see_other
    assert_not Booking.exists?(first.id)
    assert_equal [1, 3], [Booking.count, booked.pieces.size]
  end

  test "the same browser finds no answers once the time is over, also before the places are given back" do
    send_answers
    get FORM, params: {places: {adult: 1}}
    assert_select "input[name='booking[name]'][value='Nora Prova']"
    travel Booking::HELD_FOR + 1.second
    get FORM, params: {places: {adult: 1}}
    assert_select "input[name='booking[name]']"
    assert_select "input[name='booking[name]'][value]", 0
    assert_equal "held", booked.state
  end

  test "another browser does not find the answers" do
    send_answers
    reset!
    get FORM, params: {places: {adult: 1}}

    assert_select "input[name='booking[name]']"
    assert_select "input[value='Nora Prova']", 0
  end

  test "changing how many come keeps what is written, and books nothing" do
    @activity.update! asks: %w[allergies]
    send_answers places: {adult: 2}, people: [{allergies: "Cacauets"}], update_numbers: 1

    assert_response :unprocessable_content
    assert_select "input[name*=allergies]", 2
    assert_select "input[name*=allergies][value=Cacauets]", 1
    assert_select "form ul[role=alert]", 0
    assert_empty Booking.all
  end

  test "the form asks only what the activity needs" do
    fields = -> { css_select("main form [name^=booking]:not([type=hidden])").map { it["name"][/\w+(?=\]\z)/] }.uniq }
    get FORM, params: {places: {adult: 1, minor: 1}}
    assert_equal %w[name email_address], fields.call

    {"phone" => %w[name email_address phone], "language" => %w[name email_address language], "allergies" => %w[name email_address allergies],
     "children" => %w[name email_address age], "photos" => %w[name email_address photos_allowed]}.each do |question, expected|
      @activity.update! asks: [question]
      get FORM, params: {places: {adult: 1, minor: 1}}
      assert_equal expected, fields.call, question
    end
    assert_select "main p", /A les activitats del Casal fem fotos i les podem publicar/
    @activity.update! asks: %w[children]
    get FORM, params: {places: {adult: 1, minor: 1}}
    assert_select "fieldset legend", {text: "Adult (18+)", count: 0}
    assert_select "fieldset legend", "Menor (6-17)"
  end

  test "what is missing is said in the language of the page" do
    @activity.update! asks: %w[children]
    send_answers places: {minor: 1}, people: [{name: "", age: ""}], name: "", language: "ja"

    assert_response :unprocessable_content
    assert_select "[role=alert] li", "お名前を入力してください"
    assert_select "[role=alert] li", "年齢を入力してください"
  end

  test "the address of a family that is known shows nothing, and the family gets the link" do
    known = contacts(:merce)
    new_page = page_after_signing_up("nova@example.com")
    known_page = page_after_signing_up(known.email_address)

    assert_equal new_page, known_page
    assert_equal known, booked.contact
    assert_not_includes response.body, known.name
    assert_equal [known.email_address], mails.last.to
    assert_equal "Nora Prova", booked.name
    assert_not_equal "Nora Prova", known.reload.name
  end

  test "whoever signs up is subscribed to nothing" do
    sign_up

    assert_equal [0, 0], [Subscription.count, SubscriptionRequest.count]
  end

  test "the mail says when, where, how to pay, the rule and the link, in the language of the person" do
    @activity.update! pay_later: %w[transfer], refund_until: "2126-10-20T12:00", pay_until: "2126-10-22T12:00"
    {"ca" => ["Inscripció confirmada: Castanyada", "divendres, 1 de novembre de 2126, 16:00", "Sala del Parc", "A la sortida nord.", "Transferència bancària", "Com a màxim el 22 d'octubre de 2126, 12:00.", "Compte per a la transferència, Banc Prova", "Fins al 20 d'octubre de 2126, 12:00 pots cancel·lar", "Telèfon de contacte 03-0000-0000"],
     "ja" => [/\Aお申し込み確定のお知らせ：/, "2126年11月1日(金) 16:00", "公園ホール", "北口の改札前。", "銀行振込", "お支払い期限：2126年10月22日 12:00", "振込先：見本銀行", "2126年10月20日 12:00までは", "連絡先の電話番号：03-0000-0000"]}.each do |language, (subject, *words)|
      sign_up language:, email_address: "nora-#{language}@example.com"
      deliver_mail
      mail = mails.last
      assert_operator subject, :===, mail.subject
      [mail.text_part, mail.html_part].each do |part|
        body = CGI.unescapeHTML(part.body.decoded)
        [*words, venues(:hall).address, venues(:hall).google_maps_url, venues(:hall).apple_maps_url].each { assert_includes body, it }
        assert_no_match(/translation missing/i, body)
      end
      assert_equal language == "ja", link_of(mail).start_with?("/ja/")
    end
  end

  test "whoever signs up after the date to pay has until the activity begins, and reads that the date to cancel has passed" do
    travel_to @activity.starts_at - 4.days
    send_answers
    follow_redirect!

    assert_select "dd", "Com a màxim el 1 de novembre de 2126, 16:00."
    assert_select "dd", /La data límit per cancel·lar i recuperar tot l'import era el 25 d'octubre/
  end

  test "one of three people is taken out from the link of the mail, and then all of it is cancelled" do
    @activity.update! asks: %w[allergies photos]
    booking = sign_up(places: {adult: 3}, people: [{name: "Nora"}, {name: "Quim", allergies: "Cacauets"}, {name: "Pia"}])
    deliver_mail
    reset!
    get link_of(mails.last)
    assert_equal ["Adult (18+) · 1: Nora", "Adult (18+) · 2: Quim", "Adult (18+) · 3: Pia"], css_select("label").map { it.text.strip }
    assert_not_includes response.body, "Cacauets"
    assert_nil cookies["casal_access"].presence

    secret = css_select("input[name=secret]").first["value"]
    patch booking_change_path, params: {secret:}
    follow_redirect!
    assert_select "[role=alert]", "Marca què vols treure."
    patch booking_change_path, params: {secret:, pieces: [booking.attendees.find { it.name == "Quim" }.id]}
    follow_redirect!
    assert_select "[role=status]", "Canvis desats."
    assert_equal [["Nora", "Pia"], 6000], [booking.reload.pieces.map(&:name).sort, booking.total]
    deliver_mail
    assert_equal "Canvi a la inscripció: Castanyada", mails.last.subject

    delete booking_change_path, params: {secret:, state: "confirmed"}
    follow_redirect!
    assert_select "h1", "Inscripció cancel·lada"
    assert_select "main form", 0
    deliver_mail
    assert_equal ["Inscripció cancel·lada: Castanyada", 3], [mails.last.subject, mails.size]
  end

  test "opening a link changes nothing, and it opens nothing else, nor anything after the activity" do
    booking = confirmed
    get booking_path(secret: booking.secret)
    assert_select "h1", "Inscripció confirmada"
    assert_equal "no-store", response.headers["cache-control"]
    ["", "wrong", identities(:carla).newsletter_secret].each do |secret|
      get booking_path(secret:)
      assert_select "h1", "Aquest enllaç ja no serveix"
    end
    get account_path
    assert_redirected_to sign_in_path

    secret = booking.secret
    travel_to @activity.ends_at
    get booking_path(secret:)
    assert_select "h1", "Aquest enllaç ja no serveix"
    delete booking_change_path, params: {secret:, state: "confirmed"}
    assert_equal "confirmed", booking.reload.state
  end

  test "whoever has signed up can cancel while the part is off, and nobody new signs up" do
    booking = confirmed
    parts(:sign_ups).switch_off
    [FORM, "/activitats/castanyada-2126/inscripcio"].each do |path|
      get path
      assert_response :not_found
    end
    first_in_line = waiting(adults: 25)
    delete booking_change_path, params: {secret: booking.secret, state: "confirmed"}
    assert_equal "cancelled", booking.reload.state

    deliver_mail
    assert_includes mails.map(&:subject), "Inscripció cancel·lada: Castanyada"
    get link_of(mails.find { it.subject == "Hi ha places per a tu: Castanyada" })
    confirm
    assert_equal "confirmed", first_in_line.reload.state
    assert_empty Incident.all
  end

  test "what a child is allergic to stays with the child, also when only children are asked and when the numbers change" do
    @activity.update! asks: %w[children]
    send_answers places: {adult: 1, minor: 1}, people: [{name: "Quim", age: "8"}]
    assert_equal [["adult", nil, nil], ["minor", "Quim", 8]], who_comes(:name, :age)

    @activity.update! asks: %w[allergies]
    send_answers places: {adult: 1, minor: 1}, people: [{}, {allergies: "Cacauets"}], then_places: {adult: 2, minor: 1}
    assert_response :unprocessable_content
    assert_select "[role=alert]", "Revisa les dades de cada persona abans de continuar."
    assert_equal [nil, nil, "Cacauets"], css_select("input[name$='[allergies]']").map { it["value"].presence }
    assert_select "select[name='places[adult]'] option[selected]", "2"

    send_answers places: {adult: 1, minor: 1}, people: [{}, {allergies: "Cacauets"}], then_places: {adult: 2, minor: 0}
    assert_response :unprocessable_content
    assert_equal 1, Booking.count
  end

  test "a sign-up that is still open after the activity began can be paid until the activity ends" do
    @activity.update! ends_at: @activity.starts_at + 60.days, sign_up_closes_at: @activity.starts_at + 30.days, places: 2
    travel_to @activity.starts_at + 1.day
    sign_up
    assert_select "dd", "Com a màxim el 31 de desembre de 2126, 16:00."
    send_answers places: {adult: 2}, wait: 1
    deliver_mail
    assert_equal ["Inscripció confirmada: Castanyada", "Llista d'espera: Castanyada"], mails.map(&:subject).sort
  end

  test "changing the numbers, or forgetting the address, does not use up the tries of the others" do
    with_rate_limits do
      11.times { send_answers email_address: "", update_numbers: 1, place: "192.0.2.#{it + 1}" }
      assert_response :unprocessable_content
      11.times { send_answers email_address: "", place: "192.0.2.#{it + 1}" }
      assert_response :unprocessable_content
      11.times { send_answers update_numbers: 1, place: "192.0.2.#{it + 1}" }
      assert_response :unprocessable_content
    end
  end

  test "whoever waited while it was free agrees to the confirmation by mail before paying" do
    make_free
    @activity.update! places: 1
    first = held
    send_answers wait: 1
    rates(:chestnuts_adult).update! price: 3000
    first.cancel
    get booking_path(secret: booked.secret)
    assert_select "#consent-text > div", 1
    assert_select "#consent-text", /confirmació per correu/

    confirm
    assert_select "[role=alert]", "Marca la casella de la confirmació per correu per continuar."
    assert_equal ["held", %w[data_abroad]], [booked.state, consents_of("nora@example.com")]
    confirm consent: css_select("input[name=consent]").sole["value"]
    assert_equal ["confirmed", %w[confirmation_by_email data_abroad]], [booked.state, consents_of("nora@example.com")]
    assert_not booked.contact.consents.any?(&:proven)
  end

  test "whoever still has to agree to the mail is told so when its sentence is withdrawn before the last click" do
    make_free
    @activity.update! places: 1
    first = held
    send_answers wait: 1
    rates(:chestnuts_adult).update! price: 3000
    first.cancel
    get booking_path(secret: booked.secret)
    consent = css_select("input[name=consent]").sole["value"]
    confirm
    legal_texts(:confirmation_by_email).editions.update_all state: "draft"
    confirm(consent:)
    assert_select "[role=alert]", booked.errors.generate_message(:base, :closed)
    assert_select "form[action='/la-meva-inscripcio/confirmacio']", 0
    assert_equal ["held", false], booked.values_at(:state, :agreed_to_mail)
  end

  test "the first step offers no more than there are, says what is sold out, and gives the list when it is full" do
    @activity.update! places: 6, most_minors: 2
    held adults: 1, aprons: 10
    options = -> { css_select("select[name^=places]").map { it.css("option").size - 1 } }
    get "/activitats/castanyada-2126/inscripcio"
    assert_equal [6, 2, 6], options.call
    assert_select "main p", "Queden 5 places. Si sou més, us podeu apuntar a la llista d'espera."
    assert_select "main span", "Esgotat"
    assert_select "select[name^=products]", 0
    assert_select "input[type=submit][value='Continua']"

    held adults: 5
    get "/activitats/castanyada-2126/inscripcio"
    assert_select "main p", /No queden places/
    assert_select "main span", "Esgotat"
    assert_equal [6, 2, 6], options.call
    assert_select "input[type=submit][value=\"Apunta'm a la llista d'espera\"]"
    get FORM, params: {places: {adult: 1}}
    assert_select "main p", /\ANo queden places/
  end

  test "whoever agreed to the mail can finish while its sentence is not published" do
    send_answers
    legal_texts(:confirmation_by_email).editions.update_all state: "draft"
    confirm

    assert_equal "confirmed", booked.state
  end

  test "a place is offered without the product that sold out meanwhile, and the page and the mail say so" do
    @activity.update! places: 2
    held
    theirs = held
    apron = rates(:chestnuts_apron)
    send_answers products: {apron.id => 2}, wait: 1
    apron.update! stock: 1
    theirs.cancel
    deliver_mail

    assert_match(/Davantal × 1: 1.200 ¥\s+Davantal × 1: Esgotat/, mails.last.text_part.body.decoded)
    get link_of(mails.last)
    assert_select "dd", "Davantal × 1: Esgotat"
    assert_equal 4200, booked.price_now
  end

  test "a product that somebody gave up is not called sold out" do
    booking = confirmed(aprons: 1)
    booking.take_out booking.products.sole
    get booking_path(secret: booking.secret)
    assert_select "dd", /Adult/
    assert_select "dd", {text: /Davantal/, count: 0}
  end

  test "whoever only buys products waits for them" do
    @activity.rates.where.not(category: "product").destroy_all
    apron = rates(:chestnuts_apron)
    apron.update! stock: 1
    cup = @activity.rates.create!(category: "product", name_ca: "Got", name_ja: "コップ", price: 100, stock: 1)
    held people: [], aprons: 1
    2.times do |step|
      get step.zero? ? "/activitats/castanyada-2126/inscripcio" : FORM, params: {products: {cup.id => 1}}
      assert_select "select[name^=products]", 1
      assert_select "main span", "Esgotat"
    end

    held people: [], products_attributes: [{rate: cup}]
    get "/activitats/castanyada-2126/inscripcio"
    assert_select "select[name='products[#{apron.id}]'] option", 2
    send_answers places: {}, products: {apron.id => 1}, wait: 1

    assert_response :see_other
    assert_equal "waiting", Booking.order(:created_at).last.state
  end

  test "nobody waits for a place because a product is sold out" do
    apron = rates(:chestnuts_apron).id
    held adults: 1, aprons: 9
    get FORM, params: {places: {adult: 1}, products: {apron => 1}}
    assert_select "select[name='products[#{apron}]'] option", 2
    assert_select "[role=alert]", {text: /ja no es pot demanar/, count: 0}

    get FORM, params: {places: {adult: 1}, products: {apron => 2}}
    assert_select "[role=alert]", /ja no es pot demanar/
    assert_select "main summary", /Davantal × 1/

    held adults: 1, aprons: 1
    send_answers products: {apron => 1}, wait: 1
    assert_response :unprocessable_content
    assert_select "[role=alert]", /ja no es pot demanar/
    assert_select "main span", "Esgotat"
    assert_select "select[name^=products]", 0
    assert_select "input[name=wait]", 0
    assert_select "main summary", {text: /Davantal/, count: 0}
    get FORM, params: {places: {adult: 1}, products: {apron => 1}}
    assert_select "[role=alert]", /ja no es pot demanar/
    send_answers products: {apron => 1}, update_numbers: 1
    assert_select "[role=alert]", /ja no es pot demanar/

    sign_up
    assert_equal 3000, booked.total
  end

  test "somebody else can take the last product while the form is being sent, and the person is not sent to the list" do
    apron = rates(:chestnuts_apron)
    apron.update! stock: 1
    while_it_is_sent(-> { held aprons: 1 }) { send_answers products: {apron.id => 1} }
    assert_response :unprocessable_content
    assert_select "[role=alert]", /ja no es pot demanar/
    assert_select "input[name=wait]", 0
    assert_select "input[name='booking[name]'][value='Nora Prova']"
    assert_nil booked

    @activity.update! places: 2
    while_it_is_sent(-> { held }) { send_answers }
    assert_select "[role=alert]", {text: /ja no es pot demanar/, count: 0}
    assert_select "input[name=wait]", 1
  end

  test "a product that the board removes while the form is being sent is said, also when something else is missing" do
    ["Nora Prova", ""].each do |name|
      kit = @activity.rates.create!(category: "product", name_ca: "Guants", name_ja: "手袋", price: 500)
      while_it_is_sent(-> { kit.destroy! }) { send_answers products: {kit.id => 1}, name: }
      assert_response :unprocessable_content
      assert_select "[role=alert]", /ja no es pot demanar/
      assert_select "input[name='booking[email_address]'][value='nora@example.com']"
    end
    assert_nil booked
  end

  test "a text that the board withdraws while the form is being sent closes it" do
    while_it_is_sent(-> { legal_texts(:data_abroad).editions.update_all state: "draft" }) { send_answers }
    assert_redirected_to "/activitats/castanyada-2126/inscripcio"
    assert_equal ["Ara mateix la inscripció no està oberta.", nil], [flash[:alert], booked]
  end

  test "an old page of an offer does not cancel what was confirmed since" do
    @activity.update! places: 1
    first = held
    send_answers wait: 1
    first.cancel
    secret = booked.secret
    get booking_path(secret:)
    decline = css_select("form[action='/la-meva-inscripcio/canvis']").sole
    confirm
    delete decline["action"], params: decline.css("input[type=hidden]").to_h { [it["name"], it["value"]] }.except("_method")
    follow_redirect!
    assert_select "[role=alert]", /ha canviat mentrestant/
    assert_equal "confirmed", booked.state

    get booking_path(secret:)
    cancel = css_select("form[action='/la-meva-inscripcio/canvis']").last
    delete cancel["action"], params: cancel.css("input[type=hidden]").to_h { [it["name"], it["value"]] }.except("_method")
    assert_equal "cancelled", booked.state
  end

  test "whoever goes back in the form keeps the last product" do
    apron = rates(:chestnuts_apron)
    apron.update! stock: 1
    @activity.update! places: 1
    2.times do
      send_answers products: {apron.id => 1}
      assert_response :see_other
      get "/activitats/castanyada-2126/inscripcio"
      assert_select "main p", "Queda 1 plaça."
      assert_select "select[name='products[#{apron.id}]'] option", 2
    end
    assert_equal 4200, booked.total
  end

  test "a couple for whom one place is not enough is offered the list" do
    @activity.update! places: 2
    get "/activitats/castanyada-2126/inscripcio"
    assert_select "main p", {text: /Queden/, count: 0}
    held
    get "/activitats/castanyada-2126/inscripcio"
    assert_select "main p", /\AQueda 1 plaça\. Si sou més/
    assert_select "select[name='places[adult]'] option", 3
    get FORM, params: {places: {adult: 2}}
    assert_select "main p", /No queden prou places per a tothom/
    assert_select "input[name=wait]", 1
  end

  test "a group that is larger than the whole activity is not offered the list, and can change its numbers" do
    @activity.update! places: 3
    get FORM, params: {places: {adult: 2, minor: 2}}
    too_many = "En aquesta activitat no hi ha lloc per a tantes persones, o no hi ha tants productes."
    assert_select "main p", too_many
    assert_select "input[name=wait]", 0
    assert_select "button[name=update_numbers]", 1
    assert_select "main input[type=submit].button", 0

    send_answers places: {adult: 2, minor: 2}
    assert_equal [too_many], css_select("main li, main p").map { it.text.strip } & [too_many]
    assert_select "[role=alert]", too_many
    assert_select "main p", {text: too_many, count: 0}
    get FORM, params: {places: {adult: 2, minor: 1}}
    assert_select "main input[type=submit].button", 1
  end

  test "when few places are left the number is said, also when a large group still fits" do
    @activity.update! places: 60
    49.times { held }
    get "/activitats/castanyada-2126/inscripcio"
    assert_select "main p", {text: /Queden/, count: 0}
    held
    get "/activitats/castanyada-2126/inscripcio"
    assert_select "main p", "Queden 10 places."
    get "/ja/activitats/castanyada-2126/inscripcio"
    assert_select "main p", "あと10名お申し込みいただけます。"
  end

  test "a booking keeps its page and its mails while a text is withdrawn, and none of them shows a gap" do
    @activity.update! pay_later: %w[cash transfer]
    sign_up_and_pay_with "transfer", email_address: "merce@example.com"
    reset!
    send_answers
    %w[contact_phone bank_account].each do |purpose|
      text = legal_texts(purpose)
      %w[ca ja].each { text.withdraw it, seen: text.reload.live_edition(it).mark }
      text.save_draft "ca", seen: nil, by: nil, title: "Buit", blocks: [{kind: "text", body: "<p>[buit]</p>"}]
    end
    follow_redirect!
    assert_select "input[name=way_to_pay][value=cash]", 1
    assert_select "main", {text: /Transferència/, count: 0}
    assert_not booked.confirm(way_to_pay: "transfer")
    @activity.update! pay_later: %w[transfer]
    assert_equal :closed, booked.obstacle
    get booking_path(secret: booked.secret)
    assert_select "dt", "Pagament"
    assert_empty css_select("dd").select { it.text.blank? }
    @activity.update! pay_later: %w[cash transfer]
    get booking_path(secret: booked.secret)
    confirm
    deliver_mail

    {"merce@example.com" => "Transferència bancària", "nora@example.com" => "Efectiu"}.each do |address, way|
      mail = mails.find { it.to == [address] }
      assert_equal "Inscripció confirmada: Castanyada", mail.subject
      [mail.text_part, mail.html_part].map { CGI.unescapeHTML it.body.decoded }.each do |body|
        assert_includes body, way
        assert_no_match(/\[|buit/, body)
      end
    end
  end

  test "the mail about a change has no account when nothing is left to pay" do
    @activity.update! pay_later: %w[transfer]
    rates(:chestnuts_adult).update! price: 0
    booking = held(aprons: 1)
    booking.confirm way_to_pay: "transfer"
    account = Nokogiri::HTML5.fragment(LegalText.words_of("bank_account")).text.lines.map(&:strip).find(&:present?)
    texts = -> { BookingMailer.with(booking: booking.reload).change.then { [it.text_part, it.html_part] }.map { CGI.unescapeHTML it.body.decoded } }
    assert_equal [true, true], texts.call.map { it.include? account }
    booking.take_out booking.products.sole
    assert_equal [false, false], texts.call.map { it.include? account }
  end

  test "whoever waits when the sign-up closes reads that no place will come" do
    @activity.update! places: 1
    theirs = confirmed
    in_line = waiting
    travel_to @activity.sign_up_closes_at + 1.minute
    get booking_path(secret: in_line.secret)
    assert_select "main p", "La inscripció s'ha tancat i ja no oferirem més places."
    assert_select "main p", {text: /Si s'allibera lloc/, count: 0}
    get booking_path(secret: theirs.secret)
    assert_select "main p", /Ho tens tot al correu/
  end

  test "what costs nothing is confirmed also without a way to pay" do
    make_free
    @activity.update! pay_later: []
    sign_up

    assert_equal "confirmed", booked.state
  end

  test "whoever can pay in two ways chooses one, and the mail speaks of that one alone" do
    @activity.update! pay_later: %w[cash transfer]
    send_answers
    confirm
    assert_select "[role=alert]", "Tria com vols pagar."
    assert_equal %w[cash transfer], css_select("input[type=radio][name=way_to_pay][required]").pluck("value")
    assert_select "dd", "T'enviem el número de compte per correu."
    confirm way_to_pay: "transfer"
    assert_equal ["confirmed", "transfer"], [booked.state, booked.way_to_pay]

    sign_up_and_pay_with "cash", email_address: "nova@example.com"
    deliver_mail
    {"nora@example.com" => ["Transferència bancària", "Efectiu"], "nova@example.com" => ["Efectiu", "Transferència bancària"]}.each do |address, (chosen, other)|
      mail = mails.find { it.to == [address] }
      [mail.text_part, mail.html_part].map { CGI.unescapeHTML it.body.decoded }.each do |body|
        assert_includes body, chosen
        assert_not_includes body, other
        assert_equal chosen == "Transferència bancària", body.include?("Banc Prova")
        assert_not_includes body, "T'enviem el número de compte"
      end
    end
  end

  test "the places that are held keep the price that was read when the board changes it" do
    send_answers
    rates(:chestnuts_adult).update! price: 4000
    follow_redirect!
    assert_select "dd", "Adult (18+) × 1: 3.000 ¥"
    assert_select "input[type=submit][value='Confirma la inscripció (3.000 ¥ a pagar)']"
    confirm

    assert_equal ["confirmed", 3000], [booked.state, booked.total]
  end

  test "the page of a booking has what can still be done with it" do
    open = ->(booking) { get booking_path(secret: booking.reload.secret) }
    @activity.update! places: 1
    lapsed = held
    in_line = waiting
    open[in_line]
    assert_equal ["Surt de la llista d'espera"], css_select("main form button").map(&:text)

    travel Booking::HELD_FOR + 1.minute
    look_for_unfinished_work
    open[lapsed]
    assert_select "h1", "S'ha acabat el temps"
    assert_select "main a[href='/activitats/castanyada-2126']", "Torna a començar"
    assert_select "main form", 0

    assert in_line.reload.accept
    open[in_line]
    assert_select "input[type=submit][value^='Confirma']"
    assert_select "main a", {text: "Canvia les dades", count: 0}
    assert in_line.reload.confirm(way_to_pay: "cash")
    @activity.reload.cancel by: members(:anna)
    open[in_line]
    assert_select "h1", "Inscripció confirmada"
    assert_select "main p", "Aquesta activitat s'ha anul·lat."
    assert_select "main form", 0
  end

  test "an age or a product that the board takes away while somebody writes is not left out in silence" do
    @activity.rates.find { it.category == "minor" }.destroy!
    send_answers then_places: {adult: 1, minor: 1}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /ja no es pot demanar/
    assert_empty Booking.all

    send_answers products: {SecureRandom.uuid_v7 => 1}
    assert_response :unprocessable_content
    assert_empty Booking.all
  end

  test "an offer that the board made impossible to pay says so, and can be taken once it is repaired" do
    make_free
    @activity.update! places: 1
    first = held
    in_line = waiting
    first.cancel
    rates(:chestnuts_adult).update! price: 3000
    sentences = editions(:confirmation_by_email_ca, :confirmation_by_email_ja)
    sentences.each { it.update_columns state: "archived" }

    get booking_path(secret: in_line.reload.secret)
    assert_response :success
    assert_select "main p", "Ara mateix la inscripció no està oberta."
    assert_equal ["No les vull"], css_select("main form button").map(&:text)
    assert_select "main input[type=submit]", 0
    post booking_confirmation_path, params: {secret: in_line.secret, seen: 3000, way_to_pay: "cash"}
    assert_equal "offered", in_line.reload.state

    sentences.each { it.update_columns state: "live" }
    @activity.reload.update! pay_later: []
    get booking_path(secret: in_line.secret)
    assert_select "main input[type=submit]", 0
    @activity.update! pay_later: %w[cash]
    get booking_path(secret: in_line.secret)
    assert_select "main input[type=submit]", 1

    @activity.update! most_adults: 0
    get booking_path(secret: in_line.secret)
    assert_select "main p", /ja no es pot demanar/
    assert_select "main input[type=submit]", 0
    @activity.update! most_adults: nil
    get booking_path(secret: in_line.secret)
    confirm consent: css_select("input[name=consent]").sole["value"]
    @activity.reload.update! pay_later: []
    get booking_path(secret: in_line.secret)
    assert_select "main p", /Ho tens tot al correu/
  end

  test "whoever is on the last step while the part goes off can finish, without a way back" do
    send_answers
    follow_redirect!
    assert_select "main a", "Canvia les dades"
    parts(:sign_ups).switch_off
    get booking_path(secret: booked.secret)
    assert_select "main a", {text: "Canvia les dades", count: 0}
    confirm
    assert_equal "confirmed", booked.state
  end

  test "an old page does not take out the rest of what somebody marked there" do
    booking = confirmed(adults: 3)
    first, second, = booking.attendees.map(&:id)
    patch booking_change_path, params: {secret: booking.secret, pieces: [first]}
    patch booking_change_path, params: {secret: booking.secret, pieces: [first, second]}
    follow_redirect!
    assert_select "[role=alert]", /ha canviat mentrestant/
    assert_equal 2, booking.reload.pieces.size
  end

  test "a product alone can be taken out" do
    booking = confirmed(aprons: 1)
    patch booking_change_path, params: {secret: booking.secret, pieces: [booking.products.sole.id]}
    follow_redirect!
    assert_select "[role=status]", "Canvis desats."
    assert_equal booking.attendees.to_a, booking.reload.pieces
  end

  test "whoever reads another price in the last step can still say no to the offer" do
    @activity.update! places: 1
    first = held
    send_answers wait: 1
    first.cancel
    get booking_path(secret: booked.secret)
    rates(:chestnuts_adult).update! price: 3500
    confirm
    assert_equal "held", booked.state
    decline = css_select("form[action='/la-meva-inscripcio/canvis']").sole
    assert_equal "No les vull", decline.text.strip
    delete decline["action"], params: decline.css("input[type=hidden]").to_h { [it["name"], it["value"]] }.except("_method")
    assert_equal "cancelled", booked.state

    send_answers
    follow_redirect!
    assert_select "form[action$='/confirmacio']", 1
    assert_select "form[action='/la-meva-inscripcio/canvis']", 0
  end

  test "a place in the list is not confirmed by mail after the sign-up has closed" do
    @activity.update! places: 1
    held
    send_answers wait: 1
    message = booked.messages.waiting.sole
    assert_predicate message, :current?
    travel_to @activity.sign_up_ends_at + 1.second
    assert_equal "waiting", booked.state
    assert_not_predicate message.reload, :current?
  end

  test "a change that cannot be made says why" do
    booking = confirmed(minors: 1, aprons: 1)
    patch booking_change_path, params: {secret: booking.secret, pieces: booking.attendees.map(&:id)}
    follow_redirect!
    assert_select "[role=alert]", /No es poden deixar només els productes/

    booking.reload.cancel
    delete booking_change_path, params: {secret: booking.secret, state: "confirmed"}
    follow_redirect!
    assert_select "[role=alert]", /ha canviat mentrestant/
  end

  test "an activity that is not public, or that was renamed, is found or not as its page is" do
    get "/activitats/no-existeix/inscripcio"
    assert_response :not_found
    @activity.update! hidden_at: Time.current
    get FORM, params: {places: {adult: 1}}
    assert_response :not_found
    @activity.update! hidden_at: nil

    assert @activity.move_to("/activitats/panellets")
    get FORM, params: {places: {adult: 1}}
    assert_response :success
  end

  test "nobody comes, a number that is not possible and a product that does not exist" do
    get FORM, params: {places: {adult: 0}}
    follow_redirect!
    assert_select "[role=alert]", "Digues quantes persones vindreu."
    get FORM, params: {places: {adult: 100_000, dog: 2}, products: {"none" => 3}}
    assert_select "summary span", "Adult (18+) × 10"
    get FORM, params: {places: "2"}
    assert_response :redirect
  end

  test "a form that a machine sends, or too many for one address, book nothing" do
    get FORM, params: {places: {adult: 1}}
    consent = css_select("input[name=consent]").sole["value"]
    form = {places: {adult: 1}, consent:, booking: {name: "Nora Prova", email_address: "nora@example.com"}}
    post_guarded FORM, form, answer: "machine"
    assert_response :unprocessable_content
    assert_select "input[name='booking[name]'][value='Nora Prova']"
    post_guarded FORM, form, origin: "https://example.org"
    assert_response :unprocessable_content
    assert_empty Booking.all

    with_rate_limits do
      10.times { post_guarded FORM, form.deep_merge(consent: ""), place: "192.0.2.#{it + 1}" }
      assert_response :unprocessable_content
      post_guarded FORM, form, place: "192.0.2.99"
      assert_redirected_to "/activitats/castanyada-2126/inscripcio"
    end
    assert_empty Booking.all
  end

  test "a mail that fails is tried again, and one that is no longer true does not leave" do
    booking = sign_up
    Fake::PostmarkGateway.fail_with ApplicationGateway::Unavailable.new("x")
    deliver_mail
    assert_equal ["pending", 1], booking.messages.sole.values_at(:state, :attempts)
    Fake::PostmarkGateway.fail_with nil
    booking.cancel
    travel 2.minutes
    look_for_unfinished_work
    assert_equal ["Inscripció cancel·lada: Castanyada"], mails.map(&:subject)
    assert_equal %w[done done], booking.messages.map(&:state)
  end

  test "an offer whose mail could not leave in time is not sent any more" do
    @activity.update! places: 1
    first = held
    send_answers wait: 1
    @activity.reload.update! sign_up_closes_at: 2.hours.from_now
    first.cancel
    offer = booked.messages.offer.sole
    assert_predicate offer, :current?
    travel_to(booked.offer_end + 1.second) { assert_not_predicate offer.reload, :current? }
    booked.accept
    assert_predicate offer.reload, :current?
    # The half hour of the last step is not the end of the offer.
    mail = BookingMailer.with(booking: booked).offer
    [mail.text_part, mail.html_part].each { assert_includes CGI.unescapeHTML(it.body.decoded), "guardem fins al #{I18n.l(booked.offer_end, format: :long, locale: :ca)}." }
    travel_to booked.offer_end + 1.second
    assert_equal "held", booked.state
    assert_not_predicate offer.reload, :current?
  end

  test "an offer ends when the board moves the opening of the sign-up to another day" do
    @activity.update! places: 1
    first = held
    send_answers wait: 1
    first.cancel
    offer = booked.messages.offer.sole
    @activity.reload.update! sign_up_opens_at: 2.days.from_now
    assert_not_predicate offer.reload, :current?
    post booking_confirmation_path, params: {secret: booked.secret, seen: 3000, way_to_pay: "cash"}
    assert_equal "offered", booked.state
  end

  test "an offer that was accepted is not confirmed either when the opening moves to another day" do
    @activity.update! places: 1
    first = held
    send_answers wait: 1
    first.cancel
    get booking_path(secret: booked.secret)
    rates(:chestnuts_adult).update! price: 4000
    confirm
    assert_equal "held", booked.state
    @activity.reload.update! sign_up_opens_at: 2.days.from_now
    confirm
    assert_select "[role=alert]", "S'ha acabat el termini per acceptar les places."
    assert_equal "held", booked.state
    assert_select "main p", "S'ha acabat el termini per acceptar les places."
    assert_equal ["No les vull"], css_select("main form button, main form input[type=submit]").map { it.text.presence || it["value"] }

    @activity.reload.update! sign_up_opens_at: 1.day.ago
    get booking_path(secret: booked.secret)
    confirm
    assert_equal "confirmed", booked.state
  end

  test "a page whose time is over has no button to confirm, before the places are given back" do
    held_too_long = held
    get booking_path(secret: held_too_long.secret)
    assert_select "form[action$='/confirmacio']"
    travel Booking::HELD_FOR + 1.second
    get booking_path(secret: held_too_long.secret)
    assert_equal "held", held_too_long.reload.state
    assert_select "main p", "S'ha acabat el temps per confirmar la inscripció. Torna a començar."
    assert_select "main a[href='/activitats/castanyada-2126']", "Torna a començar"
    assert_select "main form", 0
  end

  test "whoever accepted an offer and needed more than the half hour confirms it while it is open" do
    @activity.update! places: 1
    first = held
    send_answers wait: 1
    first.cancel
    booked.accept
    travel Booking::HELD_FOR + 1.second
    get booking_path(secret: booked.secret)
    assert_select "main p", /#{Regexp.escape I18n.l(booked.offer_end, format: :long, locale: :ca)}/
    adult = rates(:chestnuts_adult).destroy!
    confirm
    assert_select "[role=alert]", /ja no es pot demanar/
    @activity.rates.create! adult.slice(:category, :price)
    confirm
    assert_equal "confirmed", booked.state
  end

  test "a confirmation or a change that could not leave before the end of the activity stays" do
    booking = sign_up places: {adult: 2}
    booking.take_out booking.attendees.first
    messages = booking.messages.to_a
    assert_equal %w[change confirmation], messages.map(&:kind).sort
    assert messages.all?(&:current?)
    travel_to @activity.reload.ends_at + 1.second
    assert messages.each(&:reload).none?(&:current?)
  end

  test "two products with one name are two lines, in the page and in the mail" do
    big = @activity.rates.create!(category: "product", name_ca: "Davantal", name_ja: "エプロン 大", price: 2000)
    booking = held(aprons: 1)
    booking.products.create! rate: big, amount: 2000
    get booking_path(secret: booking.secret)
    lines = ["Davantal × 1: 1.200 ¥", "Davantal × 1: 2.000 ¥"]
    assert_equal lines, css_select("dd").map { it.text.strip }.grep(/Davantal/).sort
    assert_equal lines, BookingMailer.with(booking: booking.reload).waiting.text_part.body.decoded.lines.map(&:strip).grep(/Davantal/).sort

    booking.products.each { it.update! cancelled_at: Time.current }
    get booking_path(secret: booking.secret)
    assert_equal ["Davantal × 1: Esgotat"] * 2, css_select("dd").map { it.text.strip }.grep(/Davantal/)
  end

  test "nobody signs up while the pages of the activities are off" do
    parts(:activities).switch_off
    [FORM, "/activitats/castanyada-2126/inscripcio"].each do |path|
      get path, params: {places: {adult: 1}}
      assert_response :not_found
    end
  end

  test "an offer that was confirmed or declined is not sent any more" do
    @activity.update! places: 2
    first = held(adults: 2)
    2.times { |number| send_answers wait: 1, email_address: "nora#{number}@example.com" }
    first.cancel
    confirmed, declined = Booking.offered.to_a
    offers = [confirmed, declined].map { it.messages.offer.sole }
    assert offers.all?(&:current?)
    confirmed.accept && confirmed.confirm(way_to_pay: "cash")
    declined.cancel
    assert_equal %w[confirmed cancelled], [confirmed.state, declined.state]
    assert offers.each(&:reload).none?(&:current?)
  end

  test "the page of whoever waits for a cancelled activity promises nothing" do
    @activity.update! places: 1
    held
    send_answers wait: 1
    get booking_path(secret: booked.secret)
    assert_select "main p", /Si s'allibera lloc/
    @activity.reload.cancel(by: members(:anna))
    get booking_path(secret: booked.secret)
    assert_select "main p", I18n.t("public.activities.status.cancelled", locale: :ca)
    assert_select "main p", {text: /Si s'allibera lloc/, count: 0}

    booked.cancel
    get booking_path(secret: booked.secret)
    assert_select "main p", "No cal que facis res més."
  end

  test "neither the names nor what they are allergic to reach the log" do
    @activity.update! asks: %w[allergies photos]
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output)
    Rails.logger.broadcast_to logger
    sign_up people: [{name: "Quim Secret", allergies: "Cacauets"}]
    Rails.logger.stop_broadcasting_to logger

    assert_includes output.string, "Processing by Open::BookingsController#create"
    ["Quim Secret", "Cacauets", "nora@example.com", "Nora Prova"].each { assert_not_includes output.string, it }
  end

  private

  # After the numbers of the form are read, and before the places are taken: where that address is counted.
  def while_it_is_sent(happening)
    store = ActionController::Base.cache_store
    store.define_singleton_method(:increment) do |key, *|
      happening = happening.call && nil if happening && key.include?("signing up")
      nil
    end
    yield
    assert_nil happening
  ensure
    store.singleton_class.remove_method :increment
  end

  def sign_up_and_pay_with(way_to_pay, **)
    send_answers(**)
    confirm way_to_pay:
  end

  def booked = Booking.all.select { it.email_address.match?(/nora|nova|merce/) || it.name == "Nora Prova" }.max_by(&:created_at)

  def consents_of(email_address) = Identity.find_by!(email_address:).contact.consents.map { it.sentence.purpose }.sort

  def who_comes(*fields) = booked.attendees.sort_by(&:category).map { |attendee| [attendee.category, *fields.map { attendee[it] }] }

  def only_aprons_few_left
    rates(:chestnuts_apron).update! stock: 3
    @activity.reload.update! most_adults: 0, most_minors: 0, most_infants: 0
    held adults: 0, aprons: 2
  end

  def make_free = @activity.rates.each { it.update! price: 0 }

  def page_after_signing_up(email_address)
    reset!
    sign_up(email_address:)
    deliver_mail
    css_select("main").to_s.gsub(email_address, "ADDRESS").gsub(/value="[^"]{40,}"/, "").gsub(/secret=[^"&]+/, "")
  end
end
