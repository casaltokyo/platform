require "test_helper"

class StaleSettingsTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier

  setup do
    @anna, @bernat = members(:anna, :bernat)
    sign_in @anna
    @activity, @venue, @post = activities(:chestnuts), venues(:hall), posts(:calcotada)
  end

  test "a venue that somebody else changed meanwhile is not saved over, until whoever wrote has seen what is there" do
    get edit_gestio_venue_path(@venue)
    travel_to Time.zone.local(2028, 2, 3, 21, 47) do
      change @venue, name_ca: "Local nou"
    end
    save_venue name_ca: "Local vell", station_ca: "Mihon", station_ja: "見本"

    assert_response :unprocessable_content
    assert_equal ["Local nou", "Reimachi"], @venue.reload.values_at(:name_ca, :station_ca)
    assert_select "form [role=alert]", /No s'ha desat\. Bernat Prova ho ha canviat el 3 de febr\., 21:47/
    assert_equal({"Nom en català:" => "Local nou", "Estació més propera, en català (no cal):" => "Reimachi", "Estació més propera, en japonès (no cal):" => "例町駅"}, there_now)
    assert_select "input[name='venue[name_ca]'][value='Local vell']"
    assert_select "input[name='venue[station_ca]'][value=Mihon]"

    save_venue name_ca: "Local vell", station_ca: "Mihon", station_ja: "見本"
    assert_redirected_to gestio_venues_path
    assert_equal ["Local vell", "Mihon"], @venue.reload.values_at(:name_ca, :station_ca)
    assert_equal @anna, @venue.last_save.saved_by
  end

  test "whoever saved after the refusal is seen too" do
    get edit_gestio_venue_path(@venue)
    change @venue, name_ca: "Un"
    save_venue name_ca: "Meu"
    change @venue, name_ca: "Dos"
    save_venue name_ca: "Meu"

    assert_response :unprocessable_content
    assert_equal "Dos", there_now["Nom en català:"]
  end

  test "what is not valid after a refusal can still be saved once it is corrected" do
    get edit_gestio_venue_path(@venue)
    save_venue name_ca: ""
    assert_response :unprocessable_content
    assert_select "form [role=alert]", {text: /No s'ha desat/, count: 0}
    save_venue name_ca: "Correcte"
    assert_equal "Correcte", @venue.reload.name_ca
  end

  test "a form that is sent again, or changed after its own save, goes on" do
    get edit_gestio_venue_path(@venue)
    form = css_select("form input[name=settings_read]").sole["value"]
    ["Un", "Un", "Dos"].each do |name_ca|
      patch gestio_venue_path(@venue), params: {settings_read: form, venue: {name_ca:}}
      assert_redirected_to gestio_venues_path, name_ca
      assert_equal name_ca, @venue.reload.name_ca
    end

    change @venue, name_ca: "Del Bernat"
    patch gestio_venue_path(@venue), params: {settings_read: form, venue: {name_ca: "Tres"}}
    assert_response :unprocessable_content
  end

  test "what the application changed after the last save is refused too, and not put on whoever saved" do
    get edit_gestio_venue_path(@venue)
    form = settings_read
    save_venue name_ca: "Un"
    @venue.reload.update! name_ca: "Un altre"
    patch gestio_venue_path(@venue), params: {settings_read: form, venue: {name_ca: "Dos"}}

    assert_response :unprocessable_content
    assert_select "form [role=alert]", /Això ha canviat mentre tenies/
  end

  test "what the form asks, who counts and how to pay later is shown in words when somebody else changed it" do
    get gestio_activity_text_path(@activity, "ca")
    change @activity, asks: %w[allergies phone], bands_without_place: %w[infant], pay_later: %w[cash transfer], refund_until: "2126-10-20T12:00", most_minors: 6
    save_activity asks: [""], bands_without_place: [""], pay_later: [""], refund_until: "", most_minors: ""

    assert_response :unprocessable_content
    assert_equal ["6", "Infant (0-5)", "Al·lèrgies i Telèfon", "Efectiu i Transferència"], there_now.values.grep(/Al·l|Infant|Efectiu|\A6\z/)
    assert_equal 5, there_now.size
    assert_equal %w[allergies phone], @activity.reload.asks
    save_activity asks: [""], bands_without_place: [""], pay_later: [""], refund_until: "", most_minors: ""
    assert_response :see_other
    assert_equal [[], [], [], nil, nil], @activity.reload.values_at(:asks, :bands_without_place, :pay_later, :refund_until, :most_minors)
  end

  test "a form that is refused shows its page also when it empties a price" do
    get gestio_activity_text_path(@activity, "ca")
    change @activity, places: 9
    save_activity rates_attributes: {"0" => {id: rates(:chestnuts_adult).id, category: "adult", price: ""}}

    assert_response :unprocessable_content
    assert_select "form [role=alert]", /No s'ha desat/
  end

  test "prices count by what they say, and one that both took away is no difference" do
    get gestio_activity_text_path(@activity, "ca")
    adult, minor = rates(:chestnuts_adult, :chestnuts_minor)
    again = adult.attributes.except("id", "created_at", "updated_at")
    adult.destroy!
    travel(1.minute) { Rate.create! again }
    save_activity places: 14
    assert_response :see_other

    get gestio_activity_text_path(@activity, "ca")
    apron = rates(:chestnuts_apron).destroy!
    save_activity rates_attributes: {"0" => {id: minor.id, category: "minor", price: minor.price}, "1" => {id: apron.id, category: "product", name_ca: "", name_ja: "", price: ""}}
    assert_response :see_other

    get gestio_activity_text_path(@activity, "ca")
    change @activity, rates_attributes: {"0" => {"id" => minor.id, "category" => "minor", "price" => ""}}
    assert_not Rate.exists?(minor.id)
    save_activity rates_attributes: {"0" => {id: minor.id, category: "minor", price: ""}}
    assert_response :see_other
  end

  test "an activity whose form is sent again keeps one of each price, and goes on" do
    get gestio_activity_text_path(@activity, "ca")
    form = settings_read
    rates_attributes = {"0" => {category: "product", name_ca: " Tassa", name_ja: "カップ", price: "800"}, "1" => {id: rates(:chestnuts_adult).id, category: "adult", price: "3500"}}
    assert_difference -> { @activity.rates.count }, 1 do
      [21, 22].each do |places|
        patch gestio_activity_path(@activity), params: {settings_read: form, text_language: "ca", path: "castanyada-nova", record: {places:, rates_attributes:}}
        assert_response :see_other
        assert_equal places, @activity.reload.places
      end
    end
  end

  test "a product with the name of another one is added next to it" do
    apron = rates(:chestnuts_apron)
    get gestio_activity_text_path(@activity, "ca")
    row = {category: "product", name_ca: apron.name_ca, name_ja: apron.name_ja}
    assert_difference -> { @activity.rates.count }, 1 do
      save_activity rates_attributes: {"0" => {id: apron.id, price: "900", **row}, "1" => {price: "1100", **row}}
    end
    assert_equal 900, apron.reload.price
  end

  test "two products of one name stay two when their form is sent again" do
    get gestio_activity_text_path(@activity, "ca")
    form = settings_read
    rows = {"0" => 800, "1" => 900}.transform_values { |price| {category: "product", name_ca: "Tassa", name_ja: "カップ", price:} }
    2.times do
      patch gestio_activity_path(@activity), params: {settings_read: form, text_language: "ca", path: "castanyada-2126", record: {rates_attributes: rows}}
      assert_response :see_other
      assert_equal [800, 900], @activity.rates.where(name_ca: "Tassa").order(:id).pluck(:price)
    end
  end

  test "the refused page says in words who, where, whether, and both names of a product" do
    get gestio_activity_text_path(@activity, "ca")
    apron = rates(:chestnuts_apron)
    change @activity, needs_sign_up: true, venue_id: @venue.id, responsible_id: @bernat.id,
      rates_attributes: {"0" => {"id" => apron.id, "category" => "product", "name_ca" => apron.name_ca, "name_ja" => "前掛け", "price" => apron.price}}
    save_activity needs_sign_up: "0", venue_id: "", responsible_id: "",
      rates_attributes: {"0" => {id: apron.id, category: "product", name_ca: apron.name_ca, name_ja: apron.name_ja, price: apron.price}}

    assert_response :unprocessable_content
    words = there_now.values
    assert_includes words, "sí"
    assert_includes words, "Sala del Parc"
    assert_includes words, "Bernat Prova"
    assert_match "#{apron.name_ca} / 前掛け", there_now["Preus:"]
  end

  test "a form that does not say what it read counts as old" do
    patch gestio_venue_path(@venue), params: {venue: {name_ca: "Un altre"}}
    assert_response :unprocessable_content
    assert_select "form [role=alert]", /Això ha canviat/
    assert_equal "Sala del Parc", @venue.reload.name_ca
  end

  test "a save that changes nothing does not put on its member what another one changed" do
    get edit_gestio_venue_path(@venue)
    form = settings_read
    change @venue, name_ca: "Del Bernat"
    get edit_gestio_venue_path(@venue)
    save_venue name_ca: "Del Bernat"
    patch gestio_venue_path(@venue), params: {settings_read: form, venue: {name_ca: "Meu"}}
    assert_select "form [role=alert]", /Bernat Prova ho ha canviat/
  end

  test "the refused page says that its venue is gone, and the next click does not save it without a word" do
    venue = Venue.create!(name_ca: "Parc", name_ja: "公園", address: "東京都見本区例町4")
    get gestio_activity_text_path(@activity, "ca")
    venue.destroy!
    change @activity, places: 9
    save_activity venue_id: venue.id
    assert_response :unprocessable_content
    assert_select "#settings [role=alert]", /Bernat Prova ho ha canviat/
    assert_select "#venue-errors [role=alert]", /algú l'ha esborrat/
  end

  test "the refused page is sent again as it is, also with a kind that the activity can no longer have" do
    secret = activities(:secret)
    secret.rates.destroy_all
    secret.reload.update! kind_name: "free", announced_at: nil
    get gestio_activity_text_path(secret, "ca")
    old = settings_read
    secret.update! announced_at: Time.current, places: 9
    patch gestio_activity_path(secret), params: {settings_read: old, text_language: "ca", record: {kind_name: "internal"}}
    assert_response :unprocessable_content
    assert_select "#settings select[name='record[kind_name]'] option[selected][value=internal]"
    patch gestio_activity_path(secret), params: {settings_read:, text_language: "ca", record: {kind_name: css_select("#settings select[name='record[kind_name]'] option[selected]").sole["value"]}}
    assert_response :unprocessable_content
    assert_select "#kind-errors [role=alert]"
  end

  test "an activity that both turned internal is not refused for the address it no longer has" do
    @activity.rates.destroy_all
    @activity.reload.update! kind_name: "free", announced_at: nil
    get gestio_activity_text_path(@activity, "ca")
    change @activity, kind_name: "internal"
    patch gestio_activity_path(@activity), params: {settings_read:, text_language: "ca", path: "castanyada-2126", record: {kind_name: "internal"}}
    assert_response :see_other
  end

  test "a form that makes an internal activity public can be sent again, although it did not say the address it got" do
    @activity = activities(:board_meeting)
    get gestio_activity_text_path(@activity, "ca")
    assert_select "form input[name=path]", 0
    form = settings_read
    [12, 12, 13].each do |places|
      patch gestio_activity_path(@activity), params: {settings_read: form, text_language: "ca", record: {kind_name: "free", places:}}
      assert_response :see_other
      assert_equal places, @activity.reload.places
    end
    assert_predicate @activity.path, :present?
  end

  test "an address that is only written in another way is no difference" do
    page = pages(:about)
    get gestio_page_text_path(page, "ca")
    old = settings_read
    assert page.save_settings({}, read: page.settings_read, by: @bernat, typed: {path: "/nosaltres"}) { page.move_to("/nosaltres") }
    patch gestio_page_path(page), params: {settings_read: old, text_language: "ca", path: "Nosaltres/"}
    assert_response :see_other
  end

  test "a form that says the same as what somebody else saved goes on" do
    get edit_gestio_venue_path(@venue)
    change @venue, name_ca: "El mateix"
    save_venue name_ca: "El mateix"
    assert_redirected_to gestio_venues_path
  end

  test "a series is not renamed over the name that somebody else gave" do
    one = series(:chestnut_party)
    get edit_gestio_series_path(one)
    change one, name: "Castanyada gran"
    patch gestio_series_path(one), params: {settings_read:, series: {name: "Castanyades"}}

    assert_response :unprocessable_content
    assert_equal({"Nom:" => "Castanyada gran"}, there_now)
    assert_select "input[name='series[name]'][value=Castanyades]"
    patch gestio_series_path(one), params: {settings_read:, series: {name: "Castanyades"}}
    assert_equal "Castanyades", one.reload.name
  end

  test "a page does not move away from the address that somebody else gave it" do
    page = pages(:about)
    get gestio_page_text_path(page, "ca")
    assert page.save_settings({}, read: page.settings_read, by: @bernat, typed: {path: "/nosaltres"}) { page.move_to("/nosaltres") }
    patch gestio_page_path(page), params: {settings_read:, text_language: "ca", path: "el-casal"}

    assert_response :unprocessable_content
    assert_equal({"Adreça:" => "/nosaltres"}, there_now)
    assert_select "#settings input[name=path][value='el-casal']"
    assert_equal "/nosaltres", page.reload.path
    patch gestio_page_path(page), params: {settings_read:, text_language: "ca", path: "el-casal"}
    assert_equal "/el-casal", page.reload.path
  end

  test "a post that was published meanwhile keeps its date, and nobody is named for it" do
    @post.update! published_at: 1.day.from_now
    get gestio_post_text_path(@post, "ca")
    @post.update! published_at: Time.zone.local(2026, 2, 1, 12)
    patch gestio_post_path(@post), params: {settings_read:, text_language: "ca", path: "calcotada", record: {author: "Un altre", published_at: 1.day.from_now, poster_id: photos(:hill).id}}

    assert_response :unprocessable_content
    assert_select "#settings [role=alert]", /Això ha canviat mentre tenies/
    assert_equal ["Data de publicació:", "Autor:", "Cartell o foto per a les llistes:"], there_now.keys
    assert_equal "1 de febrer de 2026, 12:00", there_now["Data de publicació:"]
  end

  test "an activity shows each setting as it is now, and gets the prices that were typed" do
    adult, minor, apron = rates(:chestnuts_adult, :chestnuts_minor, :chestnuts_apron)
    rates(:chestnuts_infant).destroy!
    get gestio_activity_text_path(@activity, "ca")
    minor.destroy!
    apron.destroy!
    @activity.rates.create! category: "infant", price: 100
    change @activity, needs_sign_up: !@activity.needs_sign_up, kind_name: "session", series_id: ""
    typed = {kind_name: "paid", needs_sign_up: !@activity.needs_sign_up, series_id: series(:chestnut_party).id, rates_attributes: {
      "0" => {id: adult.id, category: "adult", price: "3500"}, "1" => {id: minor.id, category: "minor", price: "1700"},
      "2" => {category: "infant", price: "200"}, "3" => {id: apron.id, category: "product", name_ca: "Davantal", name_ja: "エプロン", price: "900"}
    }}
    save_activity(**typed)

    assert_response :unprocessable_content
    assert_equal ["Sessió d'una sèrie: Patufets, classe oberta, club de lectura", "res"], there_now.values_at("Tipus:", "Activitat de cada any:")
    assert_equal "Adult (18+): 3.000 ¥ i Infant (0-5): 100 ¥", there_now["Preus:"]
    assert_equal 3000, adult.reload.price
    %w[3500 1700 200 900].each { |price| assert_select "input[name$='[price]'][value='#{price}']", 1 }

    typed[:rates_attributes].transform_values!.with_index { |rate, place| rate.merge(id: css_select("input[name='record[rates_attributes][#{place}][id]']").first&.[]("value")) }
    save_activity(**typed)
    assert_response :see_other
    assert_equal [["adult", 3500], ["minor", 1700], ["infant", 200], ["product", 900]], @activity.reload.rates.map { [it.category, it.price] }
  end

  test "what a phase, a text or a photo of the lists changes is no reason to refuse the settings" do
    get gestio_activity_text_path(@activity, "ca")
    @activity.save_draft "ca", seen: @activity.newest_edition("ca").mark, by: @bernat, title: "Un altre títol", blocks: []
    @activity.update! hidden_at: Time.current
    save_activity places: 12
    assert_response :see_other
    assert_equal 12, @activity.reload.places
  end

  test "a venue or a series that was deleted while the settings were open is said" do
    venue = Venue.create!(name_ca: "Parc", name_ja: "公園", address: "東京都見本区例町4")
    get gestio_activity_text_path(@activity, "ca")
    [venue, one = Series.create!(name: "Calçotada")].each(&:destroy!)
    save_activity venue_id: venue.id, series_id: one.id

    assert_response :unprocessable_content
    assert_select "#venue-errors [role=alert]", /algú l'ha esborrat/
    assert_select "#series-errors [role=alert]", /algú l'ha esborrat/
  end

  test "every setting of every form has the words of its label and of its value" do
    Rails.application.eager_load!
    kinds = ApplicationRecord.descendants.select { it.include?(HasSettings) }
    assert_operator kinds.size, :>=, 7
    kinds.each do |kind|
      record = kind.first
      kind.settings.each do |name|
        assert name == :path || ["gestio.#{record.model_name.plural}.fields", "activerecord.attributes.#{record.model_name.i18n_key}"].any? { I18n.exists? "#{it}.#{name.to_s.delete_suffix("_id")}" }, "#{kind} #{name}"
        assert_no_match(/translation missing/i, "#{helpers.setting_label(record, name)} #{helpers.setting_in_words(record, name)}")
      end
    end
  end

  private

  def helpers = Gestio::BaseController.helpers
  def settings_read = css_select("form input[name=settings_read]").sole["value"]
  def there_now = css_select("form [role=alert] dl > div").to_h { |row| [row.at("dt").text, row.at("dd").text] }

  # What the other member does in a form of their own.
  def change(record, **settings)
    other = record.class.find(record.id)
    assert other.save_settings(settings, read: other.settings_read, by: @bernat), other.errors.full_messages.to_s
    record.reload
  end

  def save_venue(**venue) = patch(gestio_venue_path(@venue), params: {settings_read:, venue:})
  def save_activity(**record) = patch(gestio_activity_path(@activity), params: {settings_read:, text_language: "ca", path: @activity.path.split("/").last, record:})
end
