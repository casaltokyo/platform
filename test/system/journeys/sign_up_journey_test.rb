require "application_system_test_case"
require "support/journey"

# Two people and one place for two: who pays, who waits, and what happens when the first gives it up.
class SignUpJourneyTest < ApplicationSystemTestCase
  include Journey

  setup do
    @activity = activities(:chestnuts)
    @activity.update! starts_at: Time.zone.local(2027, 1, 31, 16), ends_at: Time.zone.local(2027, 1, 31, 20), sign_up_closes_at: Time.zone.local(2027, 1, 30, 20), places: 2, refund_until: nil
    on_a_phone
  end

  test "somebody pays on the site, another waits, both hear of it, and the place goes from one to the other" do
    sign_up "Nora Prova", "nora@example.com", adults: 2
    pay
    the_second_one_waits
    everybody_is_reminded
    the_first_gives_it_up
    the_second_one_gets_it
  end

  private

  def sign_up(name, address, adults:)
    visit "/activitats"
    click_on "Castanyada", match: :first
    scroll_to find("#sign_up")
    find_by_id("places-adult").select adults.to_s
    find("turbo-frame#places input[type=submit]").click
    fill_in "booking[name]", with: name
    fill_in "booking[email_address]", with: address
    check "consent"
  end

  def pay
    click_on I18n.t("open.bookings.form.next", locale: :ca)
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.held", locale: :ca)
    choose I18n.t("bookings.details.ways.online", ways: nil, locale: :ca).delete_suffix("）").strip, exact: false
    find("form[action$='/confirmacio'] input[type=submit]").click
    assert_selector "h1", text: I18n.t("open.payments.new.title", locale: :ca)
    find("#card-number input").set "4242 4242 4242 4242"
    find("button[value=card]:enabled").click
    assert_selector "h1", text: I18n.t("open.payments.show.title", locale: :ca)
    stripe_says "payment_intent.succeeded", Payment.sole
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.confirmed", locale: :ca), wait: 10
    let_the_platform_work
    assert_equal ["confirmed", 6_000], Payment.sole.then { [it.payable.state, it.amount] }
  end

  def the_second_one_waits
    as_a_visitor
    visit @activity.path
    assert_text "No queden places"
    scroll_to find("#sign_up")
    find("turbo-frame#places input[type=submit]").click
    fill_in "booking[name]", with: "Roger Inventat"
    fill_in "booking[email_address]", with: "roger-espera@example.com"
    check "consent"
    click_on I18n.t("open.bookings.form.wait", locale: :ca)
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.waiting", locale: :ca)
    let_the_platform_work
    mail_to "roger-espera@example.com"
  end

  def everybody_is_reminded
    travel_to Time.zone.local(2027, 1, 28, 9)
    perform_enqueued_jobs { GuestRemindersJob.perform_later }
    on_a_computer
    as members(:anna)
    visit gestio_tasks_path
    click_on "Mira'l i aprova'l"
    accept_confirm { click_on "Envia'l a 1 persona" }
    assert_text "S'està enviant a 1 persona."
    let_the_platform_work
    assert_match "T'hi esperem", words_of(mail_to("nora@example.com", about: "Recordatori"))
  end

  def the_first_gives_it_up
    as_a_visitor
    on_a_phone
    visit link_in(mail_to("nora@example.com", about: "Castanyada"), containing: "la-meva-inscripcio")
    accept_confirm { click_on I18n.t("open.bookings.changes.cancel_all", locale: :ca) }
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.cancelled", locale: :ca)
    let_the_platform_work
  end

  def the_second_one_gets_it
    visit link_in(mail_to("roger-espera@example.com"), containing: "la-meva-inscripcio")
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.offered", locale: :ca)
  end
end
