require "application_system_test_case"
require "support/journey"
require "support/patufets"

# A session from the calendar that the families get to the money that goes back.
class PatufetsJourneyTest < ApplicationSystemTestCase
  include Journey
  include Patufets

  setup do
    two_weeks_before_the_session
    Part.where(name: Part::PAID_ONLINE).find_each(&:switch_on)
    travel_to Time.zone.local(2027, 1, 10, 12)
  end

  test "a family hears of a session, signs two children up and pays, the teacher sees them, and the session is called off" do
    the_families_get_the_calendar
    the_families_get_the_details
    a_parent_signs_up_from_the_mail
    the_teacher_opens_the_list
    the_session_is_called_off
  end

  private

  def the_families_get_the_calendar
    as members(:anna)
    visit "/gestio/patufets/#{@session.term.id}"
    click_on "Prepara el calendari"
    send_the_notice
    mail_to "merce@example.com", about: "Calendari dels Patufets"
  end

  def the_families_get_the_details
    visit gestio_activity_guest_notices_path(@session)
    click_on "Prepara'l ara"
    send_the_notice
  end

  def send_the_notice
    accept_confirm { find(:button, text: /\AEnvia'l a \d+ person/).click }
    assert_text "S'està enviant"
    let_the_platform_work
  end

  def a_parent_signs_up_from_the_mail
    on_a_phone
    as_a_visitor
    visit link_in(mail_to("merce@example.com", about: "Pròxima sessió dels Patufets"), containing: "els-castells-2126")
    click_on "Entra", match: :first
    fill_in "Adreça electrònica", with: "merce@example.com"
    perform_enqueued_jobs { click_on("Envia'm un codi") && assert_text("Escriu el codi") }
    fill_in "Codi de sis xifres", with: mail_to("merce@example.com", about: "codi").subject[/\d{6}/]
    click_on "Entra"
    click_on "Ara no"

    check "Pau Inventat, 5 anys", allow_label_click: true
    check "Nil Inventat", allow_label_click: true, exact: false
    find("turbo-frame#places input[type=submit], main form input[type=submit]", match: :first).click
    assert_selector "h2", text: "Qui ve"
    check "consent" if has_css?("#consent", wait: 0)
    fill_in "booking[name]", with: "Mercè Prova"
    click_on I18n.t("open.bookings.form.next", locale: :ca)
    pay
  end

  def pay
    choose I18n.t("bookings.details.ways.online", ways: nil, locale: :ca).delete_suffix("）").strip, exact: false
    find("form[action$='/confirmacio'] input[type=submit]").click
    find("#card-number input").set "4242 4242 4242 4242"
    find("button[value=card]:enabled").click
    assert_selector "h1", text: I18n.t("open.payments.show.title", locale: :ca)
    stripe_says "payment_intent.succeeded", Payment.sole
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.confirmed", locale: :ca), wait: 10
    assert_equal ["Nil Inventat", "Pau Inventat"], Payment.sole.payable.attendees.map(&:name).sort
  end

  def the_teacher_opens_the_list
    as members(:anna)
    on_a_computer
    visit "/gestio/activitats/#{@session.id}/llista"
    fill_in "Per a qui és", with: "Dolors"
    click_on "Fes l'enllaç"
    assert_text "L'enllaç per a Dolors ja està fet"

    as_a_visitor
    on_a_phone
    visit session_sheet_path(secret: @session.sheet_links.sole.secret)
    assert_text "Pau Inventat, 5 anys"
    assert_text "No li feu fotos."
  end

  def the_session_is_called_off
    as members(:anna)
    on_a_computer
    visit gestio_activity_text_path(@session, "ca")
    accept_confirm { click_on "Anul·la l'activitat" }
    assert_selector "h1", text: "Devolucions: El cos i els castells"
    accept_confirm { find(:button, text: /\ATorna \d/).click }
    assert_text "Les devolucions estan en marxa."
    let_the_platform_work
    assert_equal [Payment.sole.amount], Refund.where.not(stripe_id: nil).pluck(:amount)

    visit gestio_tasks_path
    click_on "Mira'l i aprova'l"
    send_the_notice
    mail_to "merce@example.com", about: "cancel·lada"
  end
end
