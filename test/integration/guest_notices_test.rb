require "test_helper"
require "support/sample_bookings"

class GuestNoticesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include SampleBookings

  setup do
    LegalText.write_missing
    @activity = activities(:chestnuts)
    sign_in members(:anna)
  end

  test "a member writes to everybody, sees the mail in both languages, and sends it" do
    confirmed
    get gestio_activity_guest_notices_path(@activity)
    post gestio_activity_guest_notices_path(@activity), params: {guest_notice: {body_ca: "", body_ja: ""}}
    assert_select "[role=alert], #base-errors", /Escriu el missatge/
    post gestio_activity_guest_notices_path(@activity), params: {guest_notice: {body_ca: "Porteu <b>abric</b>.", body_ja: "上着をお持ちください。"}}
    follow_redirect!
    assert_select "#mail [lang=ca]", /Missatge del Casal: Castanyada.*Porteu <b>abric<\/b>/m
    assert_select "#mail [lang=ja]", /カザルからのお知らせ：焼き栗の会.*上着/m

    press "Envia'l a 1 persona"
    assert_select "[role=status]", "S'està enviant a 1 persona."
    perform_enqueued_jobs only: CarryOutJob
    get path
    assert_select "#sending", /Ha sortit per a 1 persona/
    assert_select "#words", 0
  end

  test "a text of the manual fills the form, and is in the mail once it is saved" do
    confirmed
    series(:chestnut_party).manual || Manual.create!(series: series(:chestnut_party))
    text = series(:chestnut_party).reload.manual.mail_texts.create!(name: "Recordatori de sempre", body_ca: "Porteu davantal.", body_ja: "エプロンをお持ちください。")
    @activity.update! starts_at: @activity.starts_at + 1.hour
    notice = @activity.guest_notices.sole
    get gestio_guest_notice_path(notice)
    get css_select("#words a").find { it.text == "Recordatori de sempre" }["href"]
    assert_select "textarea[lang=ca]", /Porteu davantal/
    assert_select "#sending", 0

    form = css_select("#words form").sole
    patch form["action"], params: {settings_read: form.at_css("[name=settings_read]")["value"], guest_notice: {body_ca: text.body_ca, body_ja: text.body_ja}}
    follow_redirect!
    assert_select "#mail [lang=ca]", /tornarem tot el que has pagat.*Porteu davantal/m
  end

  test "whoever may not have got it is named, with the way to the list" do
    booking = confirmed name: "Nora Prova"
    notice = GuestNotice.create!(activity: @activity, kind: "message", body_ca: "Hola", body_ja: "こんにちは。")
    assert notice.send_out(by: members(:anna), seen: notice.sending_mark)
    notice.batches.sole.update_columns state: "failed", left_at: Time.current
    get gestio_guest_notice_path(notice)
    assert_select "#unclear a[href='#{gestio_activity_guest_list_path(@activity, anchor: ActionView::RecordIdentifier.dom_id(booking))}']", "Nora Prova"

    notice.deliveries.sole.update! state: "refused", refusal: 406
    get gestio_guest_notice_path(notice)
    assert_select "#unclear", 0
    assert_select "#refused a", "Nora Prova"
  end

  test "a page that is older than the activity sends nothing, and a member can decide that it is not needed" do
    confirmed
    @activity.update! starts_at: @activity.starts_at + 1.hour
    notice = @activity.guest_notices.sole
    get gestio_guest_notice_path(notice)
    @activity.update! starts_at: @activity.starts_at + 1.hour
    press "Envia'l a 1 persona"
    assert_select "[role=alert]", /ha canviat l'activitat/
    assert_empty notice.deliveries

    get gestio_activity_guest_notices_path(@activity)
    assert_select "nav a", /Avisos\s+\(1\)/
    delete gestio_guest_notice_path(notice)
    follow_redirect!
    assert_select "#notices", /No es va enviar/
    get gestio_tasks_path
    assert_response :success
  end

  test "a notice that was sent keeps saying what it said, and takes no other words" do
    confirmed
    first = @activity.starts_at
    @activity.update! starts_at: first + 1.hour
    notice = @activity.guest_notices.sole
    get gestio_guest_notice_path(notice)
    form = css_select("#words form").sole
    fields = form.css("input[name]").to_h { [it["name"], it["value"]] }
    press "Envia'l a 1 persona"
    @activity.update! starts_at: first

    patch form["action"], params: fields.merge("guest_notice[body_ca]" => "Porteu abric.")
    follow_redirect!
    assert_select "[role=alert]", 1
    assert_select "#sending", /Enviat|enviar/
    assert_select "#mail [lang=ca]", /Abans:/
    assert_nil notice.reload.body_ca
  end

  test "the task of a notice leads to it" do
    confirmed
    @activity.update! starts_at: @activity.starts_at + 1.hour
    get gestio_tasks_path
    assert_select "a[href=?]", gestio_guest_notice_path(@activity.guest_notices.sole)
  end

  test "the places that are not paid in time are apart, with a button that releases them" do
    booking = confirmed name: "Nora Prova"
    get gestio_payments_path
    assert_select "#unpaid li", /Nora Prova/
    assert_select "#overdue", 0

    @activity.update! pay_until: 2.days.ago
    get gestio_payments_path
    assert_select "#unpaid", 0
    button = css_select("#overdue li form").find { it["action"] == gestio_booking_path(booking) }
    booking.money_came way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna)
    delete button["action"], params: button.css("input[name]").to_h { [it["name"], it["value"]] }.except("_method")
    assert booking.reload.confirmed?
    booking.payments.sole.undo_receipt
    delete button["action"], params: button.css("input[name]").to_h { [it["name"], it["value"]] }.except("_method")
    assert_redirected_to gestio_payments_path
    assert booking.reload.cancelled?
    get gestio_payments_path
    assert_select "#given-up li", /Nora Prova/
    assert_select "#given-up form[action='#{gestio_booking_path(booking)}']", 0
  end

  private

  def press(label)
    form = css_select("form").find { |form| form.css("button, input[type=submit]").any? { (it["value"] || it.text) == label } }
    post form["action"], params: form.css("input[name]").to_h { [it["name"], it["value"]] }
    follow_redirect!
  end
end
