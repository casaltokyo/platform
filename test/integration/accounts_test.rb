require "test_helper"
require "support/query_count"
require "support/sample_bookings"
require "support/sample_grant_year"

class AccountsTest < ActionDispatch::IntegrationTest
  include ActionView::RecordIdentifier
  include QueryCount
  include SampleBookings
  include SampleGrantYear

  setup do
    PhotoRefusal.delete_all
    Child.update_all photos_allowed: true
    fill_in_year
    sign_in members(:anna)
  end

  test "the accounts of a year show what each activity brought in, cost and left" do
    OtherIncome.create! activity: @party, amount: 40_000, way: "cash", received_on: Date.new(2026, 11, 14), description: "Parada", added_by: members(:anna)
    get gestio_accounts_path

    assert_select "h1", "Comptes del 2026-27"
    assert_equal ["Castanyada de prova 14 de nov.", "40.000 ¥", "33.333 ¥", "6.667 ¥"], cells("##{dom_id @party}")
    assert_equal ["Total", "40.000 ¥", "47.433 ¥", "-7.433 ¥"], cells("#total")
    get css_select("##{dom_id @party} a").sole["href"]
    assert_select "#balance div:last-child", /Saldo\s*6\.667 ¥/
    assert_select "nav a[aria-current=page]", "Comptes"
  end

  test "the activities without a date have accounts too, and an unknown year has none" do
    get gestio_activity_accounts_path(activities(:adult_classes))
    assert_select "#balance", /Despeses aprovades\s*8\.000 ¥/
    get gestio_accounts_path(any: 1999)
    assert_response :not_found
  end

  test "before the board has created any year the pages say so" do
    [Expense, GrantSample].each(&:delete_all)
    LessonPack.update_all activity_id: nil
    Activity.where.not(purpose: nil).delete_all
    GrantYear.delete_all
    [gestio_accounts_path, gestio_grant_report_path].each do |path|
      get path
      assert_response :success
      assert_select "main a[href='#{gestio_grant_years_path}']", "Anys de subvenció"
    end
  end

  test "a line at 48% shows the euros that are missing to reach 60% and 80%" do
    @year.update! to_justify_l1: "14.27", granted_l1: 10
    get gestio_grant_report_path

    assert_select "#L1 [data-state=lost]", /48% justificat/
    assert_equal ["Falten 1,72 € (uns 277 ¥) per arribar al 60%.", "Falten 4,57 € (uns 734 ¥) per arribar al 80%."], css_select("#L1 ul li").map { it.text.squish }
    assert_select "#L2 [data-state=cut]", /69,2% justificat/
    assert_select "#L3 [data-state=whole]", /83% justificat/
    assert_select "#L4 dd", "no se sap"
    assert_select "#whole", /295,53 € de cost i 264,38 € imputats/
  end

  test "what is left out is shown apart, with its reason" do
    row(@party.id, 7_000, left_out_because: "Menjar que no és elegible")
    get gestio_grant_report_path

    assert_select "#left-out li", 1
    assert_select "#left-out li", /Menjar que no és elegible.*7\.000 ¥/m
  end

  test "without a rate there are no euros, and the form asks for it" do
    @year.update! rate: nil
    get gestio_grant_report_path
    assert_select "[role=note]", /cal el tipus de canvi/
    assert_select "#lines", 0
    get gestio_grant_report_line_path("L2")
    assert_select "[role=note]", /cal el tipus de canvi/
    assert_select "#rows", 0

    save_amounts rate: "200", rate_option: "a) Del dia", granted_l2: "210.63", to_justify_l2: "419.75"
    assert_redirected_to gestio_grant_report_path(any: 2026)
    assert_equal "a) Del dia", @year.reload.rate_option
    assert_equal [200, BigDecimal("210.63"), BigDecimal("419.75")], @year.reload.then { [it.rate, it.granted("L2"), it.to_justify("L2")] }
  end

  test "a grant above what has to be spent is refused, and what was typed stays" do
    save_amounts rate: "0"
    assert_response :unprocessable_content
    assert_select "#grant_year_rate_errors [role=alert]"
    save_amounts granted_l2: "500"

    assert_response :unprocessable_content
    assert_select "#grant_year_granted_l2_errors", /girats/
    assert_select "input[name='grant_year[granted_l2]'][value='500']"
    assert_select "#L2 dd", "150,00 €"
  end

  test "the page of the years leads to the amounts of each, and today's year is the one that opens" do
    travel_to Time.zone.local(2026, 12, 1, 12)
    GrantYear.beginning_in 2027
    get gestio_grant_years_path
    get css_select("##{dom_id @year} a").sole["href"]
    assert_select "h1", "Justificació del 2026-27"
    [gestio_grant_report_path, gestio_accounts_path].each do |path|
      get path
      assert_select "h1", /2026-27/
      get path, params: {any: 2027}
      assert_select "h1", /2027-28/
    end
  end

  test "what has no line, and income without any receipt, are shown apart" do
    @glue.update_columns grant_line: nil
    walk = activity_on(Date.new(2026, 11, 28), "Passejada de prova")
    OtherIncome.create! activity: walk, amount: 5_000, way: "cash", received_on: Date.new(2026, 11, 28), description: "Parada", added_by: members(:anna)
    get gestio_grant_report_path

    assert_select "#without-line li", 1
    assert_select "#without-line li", /3\.333 ¥/
    assert_select "#income-apart li", /Passejada de prova\s*5\.000 ¥/
  end

  test "another line says where the income of its activity is" do
    @glue.update_columns grant_line: "L1"
    get gestio_grant_report_line_path("L1")
    assert_select "#by-activity tbody th", /Castanyada de prova.*Els ingressos són a la línia L2\./m
  end

  test "two members who type the amounts at once do not write over each other" do
    get gestio_grant_report_path
    read = settings_read
    @year.update! granted_l2: 111
    patch gestio_grant_year_amounts_path(@year), params: {settings_read: read, grant_year: {granted_l2: "120"}}

    assert_response :unprocessable_content
    assert_select "[role=alert] dd", "111.0"
    assert_equal 111, @year.reload.granted("L2")
  end

  test "the page of a line has the rows to paste, what to look at, and the totals by concept and activity" do
    @glue.update_columns paid_on: nil
    get gestio_grant_report_line_path("L2")

    blocks = report.line("L2").rows.blocks
    assert_equal blocks.values, css_select("#rows textarea").map { it.text.delete_prefix("\n") }
    assert_select "##{dom_id @glue}", /Falta la data de pagament/
    assert_select "#totals", /3 files: 207,69 € de cost i 176,54 € imputats/
    assert_equal ["Total", "207,69 €", "176,54 €"], cells("#concepts tfoot tr")
    assert_equal ["Castanyada de prova", "207,69 €", "0,00 €", "0,00 €"], cells("#by-activity tbody tr")
    assert_select "#charged-too-much", /Rebaixa 26,54 €/
    get gestio_grant_report_line_path("L5")
    assert_response :not_found
  end

  test "the causes of earlier refusals are told before pasting" do
    @paper.update_columns issued_on: Date.new(2026, 9, 30)
    get gestio_grant_report_line_path("L2")

    assert_select "##{dom_id @paper} li", /30\/9\/2026/
  end

  test "the pages ask no more of the database for many receipts than for a few" do
    paths = [gestio_grant_report_path, gestio_grant_report_line_path("L2")]
    few = paths.map { |path| queries { get path } }
    8.times { |number| row(@party.id, 100 + number, number: "R-1#{number}") }

    assert_equal few, paths.map { |path| queries { get path } }
  end

  test "the texts of an activity are there to paste, and a photo waits until a member has looked for a minor without an answer" do
    walk = activities(:walk)
    child_came_to walk
    photo = photos(:hill).tap { it.update_columns created_at: walk.ends_at }
    path = gestio_activity_memorandum_path(walk)
    get path
    assert_select "#description textarea", /Vam caminar plegats/
    assert_select "#texts dd", "17 assistents · 12 adults · 4 menors de 6 a 17 anys · 1 infant de 0 a 5 anys"

    patch gestio_activity_memorandum_sample_path(walk), params: {settings_read:, grant_sample: {photo_ids: ["", photo.id]}}
    follow_redirect!
    assert_select "#ready", 0
    assert_select "##{dom_id photo, :check} li", /menor sense permís/
    people = css_select("##{dom_id photo, :check} input[name='people[]']").pluck("value")
    assert_equal 1, people.size

    post gestio_activity_memorandum_photo_check_path(walk), params: {photo_id: photo.id, people:}
    follow_redirect!
    assert_select "##{dom_id photo, :check}", 0
    assert_select "#ready li", 1
  end

  test "a sample that somebody changed meanwhile, or with too many photos, is not saved" do
    walk = activities(:walk)
    path = gestio_activity_memorandum_sample_path(walk)
    get gestio_activity_memorandum_path(walk)
    read = settings_read
    grant_samples(:walk).update! photo_ids: []
    patch path, params: {settings_read: read, grant_sample: {photo_ids: ["", photos(:hill).id]}}

    assert_response :unprocessable_content
    assert_select "[role=alert] dt", "Fotos de la mostra:"
    assert_empty grant_samples(:walk).reload.photo_ids

    ids = Array.new(GrantSample::MOST + 1) { SecureRandom.uuid }
    Photo.insert_all ids.map { photos(:hill).attributes.merge("id" => it) }
    patch path, params: {settings_read:, grant_sample: {photo_ids: ["", *ids]}}
    assert_response :unprocessable_content
    assert_select "#photo_ids-errors [role=alert]", "Tria 12 fotos com a màxim."
  end

  test "a photo that was deleted since is not counted" do
    activities(:walk).update_columns starts_at: Time.zone.local(2026, 11, 28, 10), ends_at: Time.zone.local(2026, 11, 28, 12), announced_at: Time.current
    get gestio_grant_report_path
    assert_select "#activities li", /1 foto/
    grant_samples(:walk).update_columns photo_ids: [SecureRandom.uuid]
    get gestio_grant_report_path
    assert_select "#activities li", {text: /1 foto/, count: 0}
    assert_select "#activities li", /#{activities(:walk).name}.*sense fotos/m
  end

  test "somebody who is not of the board finds none of it" do
    reset!
    sign_in identities(:carla)
    [gestio_accounts_path, gestio_grant_report_path, gestio_grant_report_line_path("L1"), gestio_activity_memorandum_path(@party), gestio_activity_accounts_path(@party)].each do |path|
      get path
      assert_response :not_found
    end
  end

  private

  def cells(row) = css_select("#{row} > *").map { it.text.squish }
  def settings_read = css_select("input[name=settings_read]").first["value"]

  def save_amounts(**amounts)
    get gestio_grant_report_path
    patch gestio_grant_year_amounts_path(@year), params: {settings_read:, grant_year: amounts}
  end

  def child_came_to(activity)
    Booking.new(activity:, name: "Persona Prova", language: "ca", state: "confirmed", attendees_attributes: [{category: "minor", name: "Pau Inventat"}]).save! validate: false
  end
end
