require "test_helper"
require "support/query_count"

class GestioActivitiesTest < ActionDispatch::IntegrationTest
  include QueryCount

  setup do
    @activity = activities(:chestnuts)
    sign_in members(:anna)
  end

  test "a new activity is tentative, with its dates, an address and a draft" do
    create title: "Sant Jordi"
    created = Activity.last

    assert_redirected_to gestio_activity_text_path(created, "ca")
    assert_equal ["tentative", "paid", Time.zone.local(2028, 4, 23, 11), "/activitats/sant-jordi-2028"], [created.phase, created.kind_name, created.starts_at, created.path]
    follow_redirect!
    assert_select "#phase h2", "Provisional"
    get created.path
    assert_response :not_found
  end

  test "a new activity without a title, or that ends before it begins, is refused next to the field" do
    assert_no_difference -> { Activity.count } do
      create title: " "
      assert_response :unprocessable_content
      assert_select "#title-errors [role=alert]", "no pot estar en blanc"
      create title: "Sant Jordi", ends_at: "2028-04-22T11:00"
      assert_response :unprocessable_content
      assert_select "#ends_at-errors [role=alert]", "ha de ser després que comenci"
      assert_select "input[name='edition[title]'][value='Sant Jordi']"
    end
  end

  test "an internal activity has no address, no button to publish and nothing for visitors" do
    create title: "Reunió", kind_name: "internal"
    follow_redirect!

    assert_nil Activity.last.path
    assert_select "#phase", /Només la veu la junta/
    assert_select "input[name=title][value='Reunió']"
    assert_select "input[name=path], input[name=short_path], input[value=Publica], a[href*=esborrany], #phase form[action*=fase]", count: 0
    assert_select "#settings [name='record[starts_at]']"
    assert_select "#settings p", {text: "No es veu", count: 0}
    assert_select "#settings" do
      assert_select "[name='record[places]'], [name*=rates_attributes], [name='record[poster_id]']", count: 0
    end
  end

  test "the board decides what the form asks, who can come and how to pay" do
    get gestio_activity_text_path(@activity, "ca")
    assert_select "#settings input[name='record[asks][]'][type=checkbox]", 5
    assert_select "#settings input[name='record[pay_later][]'][checked]", 1
    save_settings asks: ["", "photos", "allergies"], bands_without_place: ["", "infant"], pay_later: ["", "transfer"], most_adults: "10", most_minors: "", most_infants: "0", pay_until: "2126-10-20T12:00", refund_until: "2126-10-21T12:00"

    assert_response :see_other
    assert_equal [%w[allergies photos], %w[infant], %w[transfer], 10, nil, 0, Time.zone.local(2126, 10, 20, 12), Time.zone.local(2126, 10, 21, 12)],
      @activity.reload.values_at(:asks, :bands_without_place, :pay_later, :most_adults, :most_minors, :most_infants, :pay_until, :refund_until)
    save_settings most_adults: "-1", refund_until: "2126-11-01T16:01"
    assert_response :unprocessable_content
    assert_select "#most_adults-errors [role=alert]"
    assert_select "#refund_until-errors [role=alert]"
  end

  test "each phase is one click, and says what is missing" do
    secret = activities(:secret)
    get gestio_activity_text_path(secret, "ca")
    assert_equal ["Anuncia la data", "Publica els detalls", "Anul·la l'activitat"], css_select("#phase button").map(&:text)
    patch gestio_activity_phase_path(secret), params: {phase: "save_the_date", text_language: "ca", seen: secret.first_text_mark}
    follow_redirect!
    assert_select "[role=status]", /S'ha anunciat la data/
    assert_equal ["Publica els detalls", "Anul·la l'activitat"], css_select("#phase button").map(&:text)

    secret.rates.destroy_all
    patch gestio_activity_phase_path(secret), params: {phase: "details", text_language: "ca", seen: secret.reload.first_text_mark}
    follow_redirect!
    assert_select "[role=alert]", /Falta el preu/
    assert_equal "save_the_date", secret.reload.phase
  end

  test "a phase does not publish a text that somebody else has changed since" do
    secret = activities(:secret)
    get gestio_activity_text_path(secret, "ca")
    seen = css_select("#phase input[name=seen]").pluck("value").uniq.sole
    secret.save_draft("ca", seen:, by: members(:bernat), title: "A mig escriure", blocks: [])

    patch gestio_activity_phase_path(secret), params: {phase: "save_the_date", text_language: "ca", seen:}
    follow_redirect!
    assert_select "[role=alert]", /algú ha canviat el text mentrestant/
    assert_equal ["tentative", "Una sorpresa"], [secret.reload.phase, secret.live_edition("ca").title]
  end

  test "a phase of a hidden activity does not say that the web shows it" do
    secret = activities(:secret)
    secret.update! hidden_at: Time.current
    patch gestio_activity_phase_path(secret), params: {phase: "save_the_date", text_language: "ca", seen: secret.first_text_mark}
    follow_redirect!
    assert_select "[role=status]", /a la web encara no es veu/
  end

  test "what is finished asks for a recap once its button is there" do
    secret = activities(:secret)
    secret.update! starts_at: 3.hours.ago, ends_at: 1.hour.ago
    get gestio_activity_text_path(secret, "ca")
    assert_select "#phase h2", "Provisional"

    secret.update! phase: "save_the_date", announced_at: 1.day.ago
    get gestio_activity_text_path(secret, "ca")
    assert_select "#phase p", /Ja ha passat i els detalls no s'han publicat/

    secret.update! phase: "details"
    get gestio_activity_text_path(secret, "ca")
    assert_select "#phase h2", "Acabada"
    assert_select "#phase button", "Publica el resum"
  end

  test "a save gives the buttons of the phases what was saved, when it is the text that they publish" do
    secret = activities(:secret)
    save_title = ->(language, title) { patch gestio_activity_text_path(secret, language), params: {seen: secret.reload.newest_edition(language)&.mark, title:}, as: :turbo_stream }
    buttons = "turbo-stream[targets='#phase input[name=seen]']"

    save_title.call("ca", "Sorpresa!")
    assert_select "#{buttons} input[value='#{secret.reload.first_text_mark}']"
    save_title.call("ja", "お楽しみ")
    assert_response :success
    assert_select "turbo-stream"
    assert_select buttons, count: 0

    # Written first in Japanese: that is the one that a phase publishes.
    secret.editions.destroy_all
    save_title.call("ja", "お楽しみ")
    save_title.call("ca", "Sorpresa!")
    assert_response :success
    assert_select buttons, count: 0
    save_title.call("ja", "お楽しみ会")
    assert_select "#{buttons} input[value='#{secret.reload.newest_edition("ja").mark}']"
  end

  test "the assistant translates an activity, a phase leaves the translation for somebody to read, and publishing it shows it" do
    get gestio_activities_path
    post gestio_activities_path, params: {edition: {title: "Taller de panellets", language: "ca"}, record: {kind_name: "free", starts_at: 1.month.from_now, ends_at: 1.month.from_now + 2.hours}}
    activity = Activity.order(:id).last
    activity.save_draft("ca", seen: activity.newest_edition("ca").mark, by: members(:anna), title: "Taller de panellets", blocks: [{kind: "text", body: "<p>Porta un davantal.</p>"}])
    translation = gestio_activity_text_translation_path(activity, "ja")
    get gestio_activity_text_path(activity, "ja")
    assert_select "#ask-translation-ja[formaction='#{translation}']"

    post translation, params: {seen: "", title: "", _method: "post"}
    assert_redirected_to gestio_activity_text_path(activity, "ja")
    perform_enqueued_jobs only: ProposalJob
    get translation
    assert_select "turbo-stream[target=translation-ja] a", "Obre-la"

    patch gestio_activity_phase_path(activity), params: {phase: "save_the_date", text_language: "ja", seen: activity.reload.first_text_mark}
    get "/ja#{activity.reload.path}"
    assert_select "h1", "Taller de panellets"

    draft = activity.draft_edition("ja")
    text = draft.blocks.sole
    patch gestio_activity_text_publication_path(activity, "ja"), params: {seen: draft.mark, title: draft.title, blocks: {text.id => {kind: "text", body: text.body.to_s}}}
    assert_redirected_to gestio_activity_text_path(activity, "ja")
    get "/ja#{activity.path}"
    assert_select "h1", "[Japanese] Taller de panellets"
    assert_select "main p", "[Japanese] Porta un davantal."
  end

  test "the text of an internal activity never goes to the assistant" do
    meeting = activities(:board_meeting)
    get gestio_activity_text_path(meeting, "ja")
    assert_select "#text-ja"
    assert_select "#ask-translation-ja", 0

    post gestio_activity_text_translation_path(meeting, "ja"), params: {seen: "", title: "", _method: "post"}
    assert_redirected_to gestio_activity_text_path(meeting, "ja")
    assert_empty TranslationRequest.all

    # Nor when it was asked for before it became internal.
    secret = activities(:secret)
    assert secret.ask_for_translation("ja", seen: secret.newest_edition("ja").mark, by: members(:anna))
    secret.rates.destroy_all
    secret.update! kind_name: "internal"
    perform_enqueued_jobs only: ProposalJob
    assert_equal "failed", Proposal.sole.state
    assert_empty Fake::OpenRouterGateway.sent
  end

  test "the settings say that the buttons next to them are those of before, for as long as they are" do
    meeting = activities(:board_meeting)
    link = "turbo-frame a[data-turbo-frame=_top]"
    get gestio_activity_text_path(meeting, "ca")
    assert_select link, 0

    {"internal" => 0, "free" => 1, "session" => 1}.each do |kind_name, links|
      save_in_frame(meeting, kind_name:)
      assert_select link, {count: links, text: "Torna a obrir aquesta pàgina per veure'ls"}, kind_name
    end
    save_in_frame meeting, kind_name: "free", ends_at: "2000-01-01T10:00"
    assert_response :unprocessable_content
    save_in_frame meeting, kind_name: "free"
    assert_select link, 1
    {"adreces-curtes" => {short_path: "/reunio"}, "enllacos-de-prova" => {person: "Dolors"}}.each do |folder, params|
      post_in_frame css_select("#settings form[action*='/#{folder}?']").sole["action"], params
      assert_select link, 1, folder
      post_in_frame css_select("#settings form[action*='/#{folder}/']").sole["action"], {_method: "delete"}
      assert_select link, 1, folder
    end
    save_in_frame meeting, kind_name: "internal"
    assert_select link, 0
  end

  test "an activity is cancelled and taken up again" do
    post gestio_activity_cancellation_path(@activity, text_language: "ja")
    assert_redirected_to gestio_activity_text_path(@activity, "ja")
    follow_redirect!
    assert_equal ["Anul·lada", ["Recupera-la"]], [css_select("#phase h2").text, css_select("#phase button").map(&:text)]
    assert_equal members(:anna), @activity.reload.cancelled_by

    delete gestio_activity_cancellation_path(@activity)
    assert_not_predicate @activity.reload, :cancelled?
    post gestio_activity_cancellation_path(activities(:walk))
    follow_redirect!
    assert_select "[role=alert]", /ja s'ha acabat/
  end

  test "the settings show what there is, and save it" do
    get gestio_activity_text_path(@activity, "ca")
    assert_select "#settings" do
      assert_select "input[name='record[starts_at]'][value='2126-11-01T16:00']"
      assert_equal %w[3000 1500 0 1200], css_select("input[name$='[price]']").filter_map { it["value"] }
      assert_select "select[name='record[venue_id]'] option[selected]", "Sala del Parc"
    end

    save_settings venue_id: "", places: "30", second_responsible_id: "", rates_attributes: {"0" => {id: rates(:chestnuts_adult).id, category: "adult", price: "3200"}, "1" => {category: "product", name_ca: "Tassa", name_ja: "カップ", price: "800", stock: "5"}}
    assert_redirected_to gestio_activity_text_path(@activity, "ca")
    @activity.reload
    assert_equal [nil, 30, nil, 3200], [@activity.venue, @activity.places, @activity.second_responsible, @activity.rates.first.price]
    assert_equal ["Davantal", "Tassa"], @activity.rates.select(&:product?).map(&:name_ca)
  end

  test "what is wrong in the settings is said next to it, and nothing is saved" do
    save_settings sign_up_closes_at: "2127-01-01T10:00", places: "0", rates_attributes: {"0" => {category: "product", name_ca: "Tassa", name_ja: "", price: "1"}}
    assert_response :unprocessable_content
    assert_select "#sign_up_closes_at-errors [role=alert]", "ha de ser abans que acabi l'activitat"
    assert_select "#places-errors [role=alert]"
    assert_select "input[name$='[name_ca]'][value=Tassa]"
    assert_select "div[id$='name_ja_errors'] [role=alert]", "no pot estar en blanc"
    assert_equal 25, @activity.reload.places
  end

  test "the settings say what is missing when the sign-up is open and its form is not shown" do
    settings = -> { get gestio_activity_text_path(@activity, "ca") }
    settings.call
    assert_select "legend", "Inscripció"
    assert_select "#missing", 0

    Part.where(name: ["sign_ups", *Part::PAID_ONLINE]).find_each(&:switch_off)
    @activity.update! pay_later: []
    editions(:contact_phone_ca, :contact_phone_ja).each { it.update_columns state: "archived" }
    settings.call
    assert_select "#missing", "La inscripció és oberta, però a la pàgina només hi surt l'adreça de correu. Falta: encendre la part «Inscripcions», triar com es pot pagar, publicar «Telèfon de contacte»."
    assert_equal [gestio_parts_path(anchor: "sign_ups"), "#pay_later", gestio_legal_text_text_path(legal_texts(:contact_phone), "ja")], css_select("#missing a").pluck("href")
    assert_select "#pay_later input[type=checkbox]"

    @activity.update! sign_up_opens_at: 1.day.from_now
    settings.call
    assert_select "#missing", 0
  end

  test "a product that was emptied stays emptied when the address of the same save is refused" do
    apron = rates(:chestnuts_apron)
    emptied = {id: apron.id, category: "product", name_ca: "", name_ja: "", price: "", stock: ""}
    save_settings path: activities(:walk).path.delete_prefix("/activitats/"), places: "30", rates_attributes: {"0" => emptied, "1" => {category: "product", name_ca: "Tassa", name_ja: "カップ", price: "800"}}
    assert_response :unprocessable_content
    assert_select "#settings input[name='record[places]'][value='30']"
    assert_equal ["", "Tassa", ""], css_select("#settings input[name$='[name_ca]']").map { it["value"].to_s }

    rows = css_select("#settings [name*='[rates_attributes]']").to_h { [it["name"], it["value"].to_s] }
    save_settings places: "30", rates_attributes: Rack::Utils.parse_nested_query(rows.to_query).dig("record", "rates_attributes")
    assert_redirected_to gestio_activity_text_path(@activity, "ca")
    assert_equal ["Tassa"], @activity.reload.rates.select(&:product?).map(&:name_ca)
  end

  test "an activity cannot lose its day" do
    save_settings starts_at: "", ends_at: ""
    assert_response :unprocessable_content
    assert_select "#starts_at-errors [role=alert]"
    assert_select "#duplicate-starts-at[value='2127-11-01T16:00']"
  end

  test "prices that the new kind cannot have stay in sight, to be emptied" do
    prices = rates(:chestnuts_adult, :chestnuts_minor, :chestnuts_infant, :chestnuts_apron).each_with_index.to_h { |rate, index| [index.to_s, {id: rate.id, category: rate.category, name_ca: rate.name_ca, name_ja: rate.name_ja, price: rate.price}] }
    save_settings kind_name: "free", rates_attributes: prices
    assert_response :unprocessable_content
    assert_select "#rates-errors [role=alert]"
    assert_select "input[name$='[price]'][value='3000']"

    save_settings kind_name: "free", rates_attributes: prices.transform_values { it.merge(price: "", name_ca: "", name_ja: "") }
    assert_equal ["free", 0], [@activity.reload.kind_name, @activity.rates.count]
  end

  test "an activity that turns internal in its settings loses its address, and gets one when it turns back" do
    secret = activities(:secret)
    secret.rates.destroy_all
    patch gestio_activity_path(secret), params: {settings_read: secret.reload.settings_read, path: "sorpresa-2126", text_language: "ca", record: {kind_name: "internal"}}
    assert_redirected_to gestio_activity_text_path(secret, "ca")
    assert_nil secret.reload.path
    patch gestio_activity_path(secret), params: {settings_read: secret.reload.settings_read, text_language: "ca", record: {kind_name: "free"}}
    assert_equal "/activitats/una-sorpresa-2126", secret.reload.path
  end

  test "settings that were read before the activity was announced do not turn it internal" do
    secret = activities(:secret)
    secret.rates.destroy_all
    secret.update! kind_name: "free"
    read_before = Activity.find(secret.id)
    settings_read = read_before.settings_read
    assert secret.enter("save_the_date", by: members(:anna))

    Activity.define_singleton_method(:find) do |*|
      singleton_class.remove_method :find
      read_before
    end
    patch gestio_activity_path(secret), params: {settings_read:, text_language: "ca", record: {kind_name: "internal"}}
    assert_response :unprocessable_content
    assert_select "#kind-errors [role=alert]", /ja s'ha anunciat/
    assert_predicate secret.reload, :visible?
  end

  test "an internal activity can move to a day before its old sign-up closed" do
    activities(:secret).rates.destroy_all
    activities(:secret).update! kind_name: "internal", sign_up_closes_at: activities(:secret).starts_at
    patch gestio_activity_path(activities(:secret)), params: {settings_read: activities(:secret).reload.settings_read, text_language: "ca", record: {starts_at: "2027-06-01T10:00", ends_at: "2027-06-01T12:00"}}
    assert_redirected_to gestio_activity_text_path(activities(:secret), "ca")
  end

  test "a text that was open when its activity turned internal is not published" do
    activities(:secret).rates.destroy_all
    activities(:secret).update! kind_name: "internal"
    put gestio_activity_text_publication_path(activities(:secret), "ca"), params: {title: "Una altra"}
    assert_response :unprocessable_content
    assert_match(/no té pàgina a la web/, response.body)
    assert_equal "Una sorpresa", activities(:secret).reload.newest_edition("ca").title
  end

  test "the settings name a holiday, and say when nobody knows yet" do
    {"2027-05-03T10:00" => /El 3 de maig de 2027 és festiu al Japó \(憲法記念日\)/, "2027-05-06T10:00" => nil, "2099-05-03T10:00" => /Encara no se sap quins dies del 2099/}.each do |time, words|
      activities(:secret).update! starts_at: time, ends_at: Time.zone.parse(time) + 1.hour
      get gestio_activity_text_path(activities(:secret), "ca")
      words ? assert_select("#settings p", words) : assert_select("#settings p", {text: /festiu/, count: 0})
    end
  end

  test "an activity is duplicated on another day" do
    post gestio_activity_duplicate_path(@activity), params: {starts_at: "2127-10-31T16:00"}
    copy = Activity.last

    assert_redirected_to gestio_activity_text_path(copy, "ca")
    assert_equal [Time.zone.local(2127, 10, 31, 16), "tentative"], [copy.starts_at, copy.phase]
    post gestio_activity_duplicate_path(@activity), params: {starts_at: ""}
    assert_response :bad_request
  end

  test "the list has the next ones, then the past ones on their own page, and never the standing ones" do
    get gestio_activities_path
    assert_equal ["Una sorpresa", "Reunió de la junta", "Castanyada", "El cos i els castells", "Sopar de germanor"], css_select("main li h2").map(&:text)
    assert_select "main li", /Provisional/
    get gestio_activities_path(quan: "passades")
    assert_equal 13, css_select("main li h2").size
    assert_equal "Passejada d'hivern", css_select("main li h2").first.text
  end

  test "the list asks the database the same for few activities and for many" do
    get gestio_activities_path(quan: "passades")
    many = queries { get gestio_activities_path(quan: "passades") }
    Activity.past.where.not(id: activities(:walk).id).destroy_all
    assert_equal queries { get gestio_activities_path(quan: "passades") }, many
  end

  test "venues are added, changed, and deleted when nothing happens there" do
    post gestio_venues_path, params: {venue: {name_ca: "Parc", name_ja: "公園", address: "東京都見本区例町4", station_ca: "", station_ja: "", meeting_point_ca: "Al banc", meeting_point_ja: ""}}
    assert_response :unprocessable_content
    assert_select "#meeting_point_ja-errors [role=alert]"
    post gestio_venues_path, params: {venue: {name_ca: "Parc", name_ja: "公園", address: "東京都見本区例町4"}}
    venue = Venue.last
    patch gestio_venue_path(venue), params: {settings_read: venue.settings_read, venue: {name_ca: "Parc nou"}}
    assert_equal "Parc nou", venue.reload.name_ca
    delete gestio_venue_path(venue)
    assert_not Venue.exists?(venue.id)

    delete gestio_venue_path(venues(:hall))
    follow_redirect!
    assert_select "[role=alert]", /hi ha activitats/
  end

  test "a series lists its activities, and they stay when it is deleted" do
    get gestio_series_index_path
    assert_select "main li a[href='#{gestio_activity_text_path(@activity, "ca")}']", "Castanyada"
    post gestio_series_index_path, params: {series: {name: "Castanyada"}}
    assert_response :unprocessable_content
    post gestio_series_index_path, params: {series: {name: "Calçotada"}}
    patch gestio_series_path(Series.last), params: {settings_read: Series.last.settings_read, series: {name: "Gran calçotada"}}
    assert_equal "Gran calçotada", Series.last.name

    delete gestio_series_path(series(:chestnut_party))
    assert_nil @activity.reload.series

    delete gestio_series_path(series(:winter_dinner))
    follow_redirect!
    assert_select "[role=alert]", /té un manual/
    assert Series.exists?(series(:winter_dinner).id)
  end

  test "a grant year is created with one click, and a second one changes nothing" do
    get gestio_grant_years_path
    assert_select "main button", "Crea el 2027-28"
    assert_select "main li", /2026-27.*Funcionament · Classes d'adults/m
    2.times { post gestio_grant_years_path, params: {year: 2027} }
    assert_equal 2, GrantYear.count
    assert_equal 4, Activity.where(kind_name: "standing").count
  end

  test "a participant finds nothing here" do
    reset!
    sign_in identities(:carla)
    [-> { get gestio_activities_path }, -> { patch gestio_activity_phase_path(activities(:secret)), params: {phase: "details"} }, -> { post gestio_grant_years_path, params: {year: 2027} }, -> { get gestio_venues_path }].each do |request|
      request.call
      assert_response :not_found
    end
    assert_equal "tentative", activities(:secret).reload.phase
  end

  private

  # As the form on the screen, which sends back what it was given.
  def save_in_frame(activity, **settings)
    opened_with_page = css_select("#settings input[name=opened_with_page]").first["value"]
    settings_read = css_select("#settings input[name=settings_read]").sole["value"]
    post_in_frame gestio_activity_path(activity), {_method: "patch", text_language: "ca", opened_with_page:, settings_read:, record: {ends_at: "2126-10-20T21:00", **settings}}
  end

  def post_in_frame(address, params)
    headers = {"Turbo-Frame" => "settings"}
    post(address, params:, headers:)
    follow_redirect!(headers:) if response.redirect?
  end

  def create(title:, kind_name: "paid", ends_at: "2028-04-23T13:00")
    post gestio_activities_path, params: {edition: {title:, language: "ca"}, record: {kind_name:, starts_at: "2028-04-23T11:00", ends_at:}}
  end

  def save_settings(path: "castanyada-2126", **record)
    patch gestio_activity_path(@activity), params: {settings_read: @activity.reload.settings_read, path:, text_language: "ca", record:}
  end
end
