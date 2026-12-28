require "support/sample_bookings"

# The session castells on 24 January 2027 at 10:00, seen from two weeks before. Pau is then 5 years old, Laia 3 and Nil,
# whom the fixtures do not have, 9.
module Patufets
  include SampleBookings

  SESSION_FORM = "/activitats/els-castells-2126/inscripcio/dades"

  private

  def two_weeks_before_the_session
    travel_to Time.zone.local(2027, 1, 10, 12)
    LegalText.write_missing
    only_paid_later
    @session = activities(:castells)
    @session.update! starts_at: Time.zone.local(2027, 1, 24, 10), ends_at: Time.zone.local(2027, 1, 24, 12)
    @family = families(:patufet)
    @pau, @laia = children(:pau, :laia)
    @nil = @family.children.create!(name: "Nil Inventat", birth_date: "2018-01-25", photos_allowed: false, test_data: true)
  end

  def booking_of(*children, by: contacts(:merce), **)
    booking = Booking.asked_for(@session.reload, places: {}, products: {}, children:, contact: by, name: "Persona Prova", email_address: by.email_address, language: "ca", **)
    booking.tap { it.consent = Consent.read_in(it.questions) }
  end

  def session_confirmed(...)
    booking_of(...).tap do
      assert it.take_places, it.errors.full_messages.to_s
      assert it.confirm(way_to_pay: "cash"), it.errors.full_messages.to_s
    end
  end
end
