# Bookings of the fixture chestnuts, which has 25 places and ten aprons, unless the test says another activity.
module SampleBookings
  private

  def only_paid_later = Part.where(name: Part::PAID_ONLINE).find_each(&:switch_off)

  def booking(adults: 1, minors: 0, infants: 0, aprons: 0, activity: activities(:chestnuts), people: nil, **)
    people ||= {"adult" => adults, "minor" => minors, "infant" => infants}.flat_map { |category, number| Array.new(number) { {category:} } }
    @_bookings_made = @_bookings_made.to_i + 1
    booking = Booking.new(activity:, name: "Persona Prova", email_address: "persona#{@_bookings_made}@example.com", language: "ca", attendees_attributes: people,
      products_attributes: Array.new(aprons) { {rate: rates(:chestnuts_apron)} }, **)
    booking.tap { it.consent ||= Consent.read_in(it.questions) }
  end

  def held(...) = booking(...).tap { assert it.take_places, it.errors.full_messages.to_s }

  def confirmed(...)
    held(...).tap do
      it.activity.update! pay_later: %w[cash]
      assert it.reload.confirm(way_to_pay: "cash"), it.errors.full_messages.to_s
    end
  end

  def waiting(...) = booking(...).tap { assert it.wait, it.errors.full_messages.to_s }

  def reasons(booking) = booking.errors.details[:base].pluck(:error)

  # The job that looks every minute for what is due.
  def look_for_unfinished_work = perform_enqueued_jobs(only: [UnfinishedWorkJob, CarryOutJob]) { UnfinishedWorkJob.perform_later }
end
