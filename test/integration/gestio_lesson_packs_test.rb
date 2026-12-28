require "test_helper"
require "support/sample_lesson_packs"

class GestioLessonPacksTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include SampleLessonPacks

  setup do
    LegalText.write_missing
    sign_in members(:anna)
  end

  test "a member makes a pack from a request, and the pupil gets the link by mail" do
    get new_gestio_lesson_pack_path(contact_id: contacts(:elna).id)
    assert_select "select[name='lesson_pack[contact_id]'] option[selected]", "Elna Prova"
    create

    pack = LessonPack.newest_first.first
    assert_equal ["Paquet de 5 classes particulars", 20_000, 5, 35.days.from_now.to_date, members(:anna)], [pack.name_ca, pack.price, pack.lesson_count, pack.expires_on, pack.offered_by]
    carry_out_all
    assert_equal ["elna@example.com"], mails.sole.to
    follow_redirect!
    assert_select "#offer input[value*='/el-meu-paquet?secret=']"
  end

  test "a pack that would be a long contract is refused with the reason" do
    pack_offers(:private_10).update! price: 50_000
    create pack_offer_id: pack_offers(:private_10).id, expires_on: 3.months.from_now.to_date.to_s
    assert_response :see_other

    pack_offers(:private_10).update! price: 55_000, weeks: 8
    create pack_offer_id: pack_offers(:private_10).id, expires_on: 3.months.from_now.to_date.to_s
    assert_response :unprocessable_content
    assert_select "[role=alert]", /contracte llarg/
  end

  test "nothing is offered while it could not be paid, or when it is no longer on sale" do
    pack_offers(:private_5).update! on_sale: false
    assert_no_difference -> { LessonPack.count } do
      create
      assert_response :unprocessable_content
      assert_select "[role=alert]", "Aquest paquet ja no és a la venda. Tria'n un altre."

      Part.where(name: Part::PAID_ONLINE).find_each(&:switch_off)
      create pack_offer_id: pack_offers(:private_10).id
      assert_response :unprocessable_content
      assert_select "#missing", /encendre una manera de pagar en línia/
      assert_select "form[action$='paquets-de-classes']", 0
    end
  end

  test "the board changes the prices, and is told why one cannot be on sale" do
    patch gestio_pack_offer_path(pack_offers(:private_10)), params: {settings_read: pack_offers(:private_10).settings_read, pack_offer: {price: 55_000, weeks: 13}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /més de dos mesos/
    assert_equal 40_000, pack_offers(:private_10).reload.price

    post gestio_pack_offers_path, params: {pack_offer: {name_ca: "Prova", name_ja: "お試し", lesson_count: 1, price: 4_000, weeks: "", on_sale: "1"}}
    assert_equal 1, PackOffer.find_by!(name_ca: "Prova").weeks
  end

  test "a member marks a lesson and undoes it, also another day" do
    pack = bought
    post gestio_lesson_pack_lessons_path(pack), params: {seen: 10, given_on: Date.current.to_s}
    follow_redirect!
    assert_select "#lessons h2", "Queden 9 classes de 10"
    assert_select "#lessons li", /Apuntada per Anna Prova/

    travel 3.days
    delete gestio_lesson_pack_lesson_path(pack, pack.lessons.sole)
    assert_equal 10, pack.reload.left
  end

  test "an expired pack says so, and takes lessons again with more time" do
    pack = bought
    travel_to pack.expires_on.next_day.noon
    sign_in members(:anna)
    get gestio_lesson_pack_path(pack)
    assert_select "#lessons form", 0
    assert_select "#lessons", /Aquest paquet va caducar el/
    post gestio_lesson_pack_lessons_path(pack), params: {seen: 10, given_on: Date.current.to_s}
    assert_match(/va caducar el/, flash[:alert])

    patch gestio_lesson_pack_path(pack), params: {settings_read: pack.settings_read, lesson_pack: {expires_on: 1.week.from_now.to_date.to_s, teacher_id: pack.teacher_id}}
    post gestio_lesson_pack_lessons_path(pack), params: {seen: 10, given_on: Date.current.to_s}
    assert_equal 9, pack.reload.left
  end

  test "what is owed to a pupil by hand is named as a pack" do
    pack = bought
    STRIPE.refuses_refunds = "charge_expired_for_refund"
    pack.last_payment.refund_by_member(by: members(:anna), seen: pack.last_payment.left, reason: "other", amount: "10000", note: "Has canviat de ciutat.")
    carry_out_all
    get gestio_reimbursement_path(pack.contact.pending_reimbursement)
    assert_select "li h3", "Devolució d'un paquet de classes"
    get gestio_refunds_path
    assert_select "#refunds li h3", "Elna Prova"
  end

  test "a day that is refused changes nothing of the page but its field" do
    pack = bought
    {"" => "no pot estar en blanc", Date.yesterday.to_s => "només pot ser més tard"}.each do |expires_on, problem|
      patch gestio_lesson_pack_path(pack), params: {settings_read: pack.settings_read, lesson_pack: {expires_on:, teacher_id: pack.teacher_id}}
      assert_response :unprocessable_content
      assert_select "#expires-errors", /#{problem}/
      assert_select "#lessons form input[name=given_on]"
    end
    pack.update_columns price: 55_000
    patch gestio_lesson_pack_path(pack), params: {settings_read: pack.settings_read, lesson_pack: {expires_on: 3.months.from_now.to_date.to_s, teacher_id: pack.teacher_id}}
    assert_select "#base-errors", /contracte llarg/
    assert_equal pack.expires_on, pack.reload.expires_on
  end

  test "the link of the teacher is made and cancelled where the pack is" do
    pack = bought
    post gestio_lesson_pack_teacher_links_path(pack)
    link = contacts(:roger).links_to_tasks.sole
    follow_redirect!
    assert_select "#teacher input[value*='/les-classes-que-faig?secret=']"

    delete gestio_lesson_pack_teacher_link_path(pack, link)
    assert_empty LessonPack.links_of(contacts(:roger))
  end

  test "an offer is taken back, and its link says so" do
    pack = offered
    post gestio_lesson_pack_cancellation_path(pack)
    assert_equal members(:anna), pack.reload.cancelled_by

    get lesson_pack_path(secret: pack.secret)
    assert_select "h1", "Paquet anul·lat"
  end

  test "a member stops a pack, and everybody sees what goes back" do
    pack = bought
    get new_gestio_lesson_pack_stop_path(pack)
    assert_select "form", /Encara no ha fet cap classe. Es torna tot, 40.000 ¥./
    assert_select "select", 0

    post gestio_lesson_pack_lessons_path(pack), params: {seen: 10, given_on: Date.current.to_s}
    get gestio_lesson_pack_path(pack)
    assert_select "#lessons a[href=?]", new_gestio_lesson_pack_stop_path(pack)
    get new_gestio_lesson_pack_stop_path(pack)
    assert_select "option", "3 classes: 12.000 ¥"
    seen = css_select("input[name=seen]").sole["value"]
    post gestio_lesson_pack_stop_path(pack), params: {seen:, stop: {because: "pupil", number: "3", note: ""}}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Escriu per què no es torna tot/
    assert_select "option[selected][value='3']"
    assert_select "input[type=radio][value=pupil][checked]"

    post gestio_lesson_pack_stop_path(pack), params: {seen:, stop: {number: "3", note: "Fins aviat."}}
    assert_response :unprocessable_content
    assert_select "input[type=radio][checked]", 0

    post gestio_lesson_pack_stop_path(pack), params: {seen:, stop: {because: "pupil", number: "3", note: "Fins aviat."}}
    follow_redirect!
    assert_select "dl", /Acabat abans d'hora.*L'alumne ho deixa.*Anna Prova.*12.000 ¥.*Fins aviat\./m
    assert_select "#lessons form, #settings, #teacher", 0
    get gestio_lesson_packs_path
    assert_select "#over li", /Acabat abans d'hora/
    get gestio_refunds_path
    assert_select "main", /Paquet de 10 classes particulars/
    get lesson_pack_path(secret: pack.secret)
    assert_select "main", /Paquet acabat.*Et tornem 12.000 ¥/m
    assert_select "main form", 0

    post gestio_lesson_pack_stop_path(pack), params: {seen:, stop: {because: "casal", note: ""}}
    assert_redirected_to gestio_lesson_pack_path(pack)
    assert_equal 1, Refund.count
  end

  test "the page to stop a pack says what a member had given back before, and lets them choose" do
    pack = bought
    pack.last_payment.return_money "faulty", amount: 4_000, note: "Una classe que no va anar bé."
    get new_gestio_lesson_pack_stop_path(pack)
    assert_select "main", /ja se n'han tornat 4.000 ¥/
    assert_select "form", {text: /Es torna tot|Es tornen totes/, count: 0}
    assert_select "option", "9 classes: 36.000 ¥"
  end

  test "the lists say what is missing before a pack can be paid, and the payments name the pack" do
    pack = bought
    get gestio_lesson_packs_path
    assert_select "#missing", 0
    assert_select "#going-on li", /Elna Prova.*Queden 10 classes de 10/m
    assert_select "#offered li", 1
    get gestio_payments_path
    assert_select "#received li", /Elna Prova.*#{pack.name_ca}/m

    Part.where(name: Part::PAID_ONLINE).find_each(&:switch_off)
    get gestio_lesson_packs_path
    assert_select "#missing", /encendre una manera de pagar en línia/
  end

  private

  def create(**)
    post gestio_lesson_packs_path, params: {lesson_pack: {pack_offer_id: pack_offers(:private_5).id, contact_id: contacts(:elna).id, teacher_id: contacts(:roger).id, language: "ca", expires_on: "", **}}
  end
end
