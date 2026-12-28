require "test_helper"
require "support/sample_bookings"

class BookingTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleBookings

  setup do
    freeze_time
    @activity = activities(:chestnuts)
  end

  test "a booking that was never saved cannot be given up" do
    never_saved = booking(adults: 2)
    assert_not never_saved.cancel
    assert_not never_saved.take_out(never_saved.attendees.first)
    assert_equal [%i[changed_meanwhile], 0], [reasons(never_saved), Booking.count]
  end

  test "places are held for half an hour, and then given back" do
    booking = held(adults: 2)
    assert_equal ["held", 30.minutes.from_now], [booking.state, booking.hold.due_at]

    travel 29.minutes
    look_for_unfinished_work
    assert_equal "held", booking.reload.state
    travel 1.minute
    look_for_unfinished_work
    assert_equal ["lapsed", 0, 25], [booking.reload.state, Incident.count, Activity::Capacity.of(@activity).places_left]
    assert_equal "done", booking.hold.state
  end

  test "places that could not be given back stay taken, and are given back at the next try" do
    booking = held
    booking.update_columns language: "xx"
    travel 30.minutes
    look_for_unfinished_work
    assert_equal ["held", "pending", 1], [booking.reload.state, booking.hold.state, booking.hold.attempts]

    booking.update_columns language: "ca"
    travel 1.minute
    look_for_unfinished_work
    assert_equal ["lapsed", "done"], [booking.reload.state, booking.hold.state]
  end

  test "nobody gets more time because the places could not be given back" do
    booking = held
    booking.update_columns language: "xx"
    travel 30.minutes
    look_for_unfinished_work
    booking.update_columns language: "ca"

    assert booking.reload.hold.due_at.future?
    assert_not booking.confirm(way_to_pay: "cash")
    assert_equal %i[too_late], reasons(booking)
  end

  test "the price is the one of the moment that the places are taken" do
    slow = booking(aprons: 1)
    slow.products.first.rate
    Rate.find(rates(:chestnuts_apron).id).update! price: 1500
    assert slow.take_places
    assert_equal 4500, slow.total
  end

  test "a booking is confirmed once, and keeps its places from then on" do
    booking = held
    @activity.update! pay_later: %w[transfer]
    assert booking.reload.confirm(way_to_pay: "transfer")
    travel 1.hour
    look_for_unfinished_work

    assert_equal ["confirmed", 1.hour.ago, "transfer", nil], [booking.reload.state, booking.confirmed_at, booking.way_to_pay, booking.hold]
    assert booking.confirm(way_to_pay: "transfer")
    assert_equal 1.hour.ago, booking.confirmed_at
  end

  test "it is not confirmed after its time, also before the job has given the places back" do
    booking = held
    @activity.update! pay_later: %w[cash]
    travel 30.minutes
    assert_not booking.reload.confirm(way_to_pay: "cash")
    assert_equal %i[too_late], reasons(booking)

    look_for_unfinished_work
    assert_not booking.confirm(way_to_pay: "cash")
    assert_equal %i[too_late], reasons(booking)
  end

  test "nobody begins once a text or the way to pay is gone, also when the form was still open" do
    left_open = booking
    %i[contact_phone data_abroad].each do |purpose|
      legal_texts(purpose).editions.update_all state: "draft"
      %i[take_places wait].each do |way|
        assert_not left_open.public_send(way)
        assert_equal %i[closed], reasons(left_open)
      end
      legal_texts(purpose).editions.update_all state: "live"
    end
    @activity.update! pay_later: []
    parts(:card_payments, :paypay).each(&:switch_off)
    assert_not left_open.take_places
    assert_equal %i[closed], reasons(left_open)
    @activity.update! pay_later: %w[cash]
    assert left_open.take_places
  end

  test "what costs money needs a way to pay that the activity takes" do
    booking = held
    @activity.update! pay_later: []
    [nil, "cash", "anything"].each do |way_to_pay|
      assert_not booking.confirm(way_to_pay:)
      assert_equal %i[way_to_pay], reasons(booking)
    end

    @activity.update! pay_later: %w[cash]
    assert_not booking.reload.confirm(way_to_pay: "transfer")
    assert booking.confirm(way_to_pay: "cash")
  end

  test "a form that was left open is refused after the sign-up has closed, and before it opens" do
    contacts_before = Contact.count
    thursday = Time.zone.local(2126, 10, 29, 23, 59)
    travel_to thursday - 1.minute
    left_open = booking
    travel_to thursday + 1.minute
    assert_not left_open.take_places
    assert_not booking.wait
    assert_equal %i[closed], reasons(left_open)

    @activity.update! sign_up_closes_at: nil, sign_up_opens_at: 1.hour.from_now
    assert_not booking.take_places
    assert_empty Booking.all
    assert_equal contacts_before, Contact.count
  end

  test "whoever had the places when the sign-up closed has the half hour to finish" do
    travel_to @activity.sign_up_ends_at - 1.minute
    booking = held
    @activity.update! pay_later: %w[cash]
    travel 10.minutes

    assert booking.reload.confirm(way_to_pay: "cash")
  end

  test "each person and each product keeps what was asked for it, whatever the price is later" do
    booking = confirmed(adults: 2, infants: 1, aprons: 1)
    assert_equal [3000, 3000, 0, 1200], booking.pieces.map(&:amount)
    rates(:chestnuts_adult).update! price: 9000
    rates(:chestnuts_apron).update! price: 1

    assert_equal 7200, booking.reload.total
    assert_equal 9000, held.total
  end

  test "one of three people is taken out, and the others stay" do
    booking = confirmed(adults: 3)
    gone = booking.attendees.first
    assert booking.take_out(gone)

    assert_equal ["confirmed", 6000, 2], [booking.state, booking.total, booking.pieces.size]
    assert_equal [Time.current, 3000], gone.reload.values_at(:cancelled_at, :amount)
    assert_equal 23, Activity::Capacity.of(@activity).places_left
    assert_not booking.take_out(gone)
    assert_equal %i[changed_meanwhile], reasons(booking)
  end

  test "a product is taken out and the place stays, and its unit is on sale again" do
    rates(:chestnuts_apron).update! stock: 1
    booking = confirmed(aprons: 1)
    assert booking.take_out(booking.products.sole)

    assert_equal ["confirmed", 3000], [booking.state, booking.total]
    held aprons: 1
  end

  test "taking out the last one cancels the booking" do
    booking = confirmed(adults: 2)
    assert booking.take_out(*booking.attendees)

    assert_equal ["cancelled", Time.current, nil], booking.values_at(:state, :cancelled_at, :cancelled_by)
  end

  test "somebody else's person is not taken out" do
    booking, other = confirmed, confirmed
    assert_not booking.take_out(other.attendees.sole)
    assert_nil other.attendees.sole.reload.cancelled_at
  end

  test "a booking is cancelled once, by the person or by a member, and gives its places back" do
    booking = held(adults: 2)
    assert booking.cancel(by: members(:anna))

    assert_equal ["cancelled", members(:anna), nil, []], [booking.state, booking.cancelled_by, booking.hold, booking.pieces]
    assert_equal 25, Activity::Capacity.of(@activity).places_left
    assert_not booking.cancel
    assert_equal members(:anna), booking.reload.cancelled_by
  end

  test "cancelling the activity ends what was not confirmed, and leaves the list and those who come" do
    coming = confirmed(adults: 22)
    open = held(adults: 3)
    line = waiting
    @activity.reload.cancel by: members(:anna)

    assert_equal %w[confirmed cancelled waiting], [coming, open, line].map { it.reload.state }
    assert_empty Booking::Hold.all
    @activity.take_up_again
    assert_equal "offered", line.reload.state
  end

  test "cancelling the activity also ends an offer" do
    @activity.update! places: 1
    first = held
    line = waiting
    first.cancel
    assert_equal "offered", line.reload.state
    @activity.reload.cancel by: members(:anna)

    assert_equal ["cancelled", members(:anna), nil], [line.reload.state, line.cancelled_by, line.hold]
  end

  test "somebody signed in is the person of the booking, whatever address was typed" do
    contacts = Contact.count
    assert_equal contacts(:merce), held(contact: contacts(:merce), email_address: "altra@example.com").contact
    assert_equal contacts, Contact.count
  end

  test "whoever is refused because it is full is not kept among the contacts, and whoever waits is" do
    @activity.update! places: 1
    held
    refused = booking
    assert_no_difference(-> { Contact.count }) { assert_not refused.take_places }
    assert_difference(-> { Contact.count }) { assert refused.wait }
  end

  test "a booking that began already does not begin again" do
    [confirmed, held].each do |booking|
      state = booking.state
      assert_not booking.wait
      assert_not booking.take_places
      assert_equal %i[changed_meanwhile], reasons(booking)
      assert_equal state, booking.reload.state
    end
  end

  test "it belongs to the person with the address, whose own data does not change" do
    @activity.update! asks: %w[phone]
    known = held(email_address: " Merce@Example.com", name: "Algú altre", phone: "03-0000-0000")
    assert_equal [contacts(:merce), "Mercè Prova", "090-0000-0000"], [known.contact, known.contact.name, known.contact.phone]
    assert_equal ["Algú altre", "03-0000-0000", "merce@example.com"], [known.name, known.phone, known.email_address]

    new = held(email_address: "nova@example.com", name: "Nova Prova", language: "ja", phone: "03-0000-0000")
    assert_equal ["Nova Prova", "ja", "nova@example.com"], [new.contact.name, new.contact.language, new.contact.email_address]
    assert_equal new.contact, held(email_address: "nova@example.com", phone: "03-0000-0000").contact
  end

  test "the form asks only what the activity needs" do
    held
    @activity.update! asks: %w[children phone photos]

    lacking = booking(minors: 1)
    assert_not lacking.take_places
    assert_equal %i[attendees.age attendees.name phone], lacking.errors.attribute_names.sort
    assert_equal 1, Booking.count

    held phone: "090-0000-0000", people: [{category: "adult", name: "Dolors Prova"}, {category: "minor", name: "Nil", age: 8}]
  end

  test "without photos only the children give a name, and nobody has to write an allergy" do
    @activity.update! asks: %w[allergies children]
    held people: [{category: "adult"}, {category: "infant", name: "Nil", age: 0}]
  end

  test "an age is that of its price" do
    {["minor", 5] => false, ["minor", 6] => true, ["minor", 17] => true, ["infant", 5] => true, ["infant", 6] => false}.each do |(category, age), valid|
      assert_equal valid, booking(people: [{category:, age:}]).valid?, "#{category} of #{age}"
    end
  end

  test "an age that is no whole number is refused, not read as 0" do
    ["abc", "3.5", "4 anys"].each do |age|
      assert_equal %i[attendees.age], booking(people: [{category: "infant", age:}]).tap(&:valid?).errors.attribute_names.uniq, age
    end
    assert booking(people: [{category: "infant", age: "4"}, {category: "adult", age: ""}]).valid?
  end

  test "a wrong address, a wrong phone, no name and nobody at all are refused" do
    {{email_address: "nobody"} => :email_address, {email_address: ""} => :email_address, {phone: "x"} => :phone, {name: " "} => :name, {people: []} => :base, {people: [], aprons: 1} => :base}.each do |wrong, field|
      refused = booking(**wrong)
      assert_not refused.take_places
      assert_equal [field], refused.errors.attribute_names, wrong.inspect
    end
  end

  test "an activity that only sells something needs no people" do
    @activity.update! most_adults: 0, most_minors: 0, most_infants: 0

    assert_equal 2400, held(people: [], aprons: 2).total
    assert_equal "places", @activity.reload.availability
  end

  test "a child without an answer about photos stays as a refusal, and an adult does not" do
    @activity.update! asks: %w[children photos]
    people = [{category: "adult", name: "Dolors Prova"}, {category: "adult", name: "Quim Prova", photos_allowed: false}, {category: "minor", name: "Nil", age: 8},
      {category: "infant", name: "Ona", age: 3, photos_allowed: true}, {category: "minor", name: "Jan", age: 7}]
    booking = held(people:)
    assert_equal 1, PhotoRefusal.count, "the fixture: nobody has signed up yet"
    @activity.update! pay_later: %w[cash]
    booking.reload.take_out booking.attendees.last
    assert booking.confirm(way_to_pay: "cash")

    refusals = booking.contact.photo_refusals
    assert_equal ["Nil", "Quim Prova"], refusals.map(&:name).sort
    assert_equal [["sign_up", booking.email_address]], refusals.pluck(:source, :email_address).uniq
    assert booking.contact.refuses_photos?

    again = held(email_address: booking.email_address, people: [{category: "minor", name: "nil", age: 8}])
    assert again.confirm(way_to_pay: "cash")
    assert_equal 2, refusals.count
  end

  test "an activity that does not ask about photos leaves no refusal, also when it asks before the person confirms" do
    booking = held(minors: 1)
    @activity.update! asks: %w[photos], pay_later: %w[cash]
    assert booking.reload.confirm(way_to_pay: "cash")
    assert_equal 1, PhotoRefusal.count
  end

  test "what the activity stopped asking while the form was open is not kept" do
    asked = {allergies: "Cacauets", name: "Nil", age: 8, photos_allowed: true}
    answers = ->(asks) do
      @activity.update! asks: %w[allergies children phone photos]
      late = booking(people: [{category: "minor", **asked}], phone: "090-0000-0000")
      Activity.find(@activity.id).update! asks: asks
      assert late.take_places, late.errors.full_messages.to_s
      [late.attendees.sole.slice(*asked.keys).compact.symbolize_keys, late.phone, late.contact.phone]
    end
    assert_equal [asked.except(:allergies), nil, nil], answers[%w[children photos]]
    assert_equal [{allergies: "Cacauets"}, "090-0000-0000", "090-0000-0000"], answers[%w[allergies phone]]
    assert_equal [{}, nil, nil], answers[[]]
  end

  test "a refusal counts when the activity stops asking before the person confirms" do
    @activity.update! asks: %w[photos], pay_later: %w[cash]
    booking = held(people: [{category: "minor", name: "Nil", age: 8}])
    @activity.reload.update! asks: []

    assert booking.reload.confirm(way_to_pay: "cash")
    assert_equal ["Nil"], booking.contact.photo_refusals.map(&:name)
  end

  test "what people are allergic to is deleted 30 days after the activity, and the rest stays" do
    bookings = [held, confirmed, waiting(adults: 25)].each { |booking| booking.attendees.first.update! name: "Quim Prova", allergies: "Cacauets" }
    allergies = -> { bookings.map { |booking| booking.attendees.reload.sort_by(&:id).filter_map(&:allergies) } }
    travel_to activities(:chestnuts).ends_at + 29.days
    RetentionJob.perform_now
    assert_equal [["Cacauets"]] * 3, allergies.call

    travel 2.days
    RetentionJob.perform_now
    assert_equal [[]] * 3, allergies.call
    assert(bookings.all? { |booking| booking.attendees.any? { it.name == "Quim Prova" } })
  end

  test "names, phones and allergies cannot be read in the database" do
    @activity.update! asks: %w[allergies phone photos]
    booking = held(name: "Dolors Prova", phone: "090-0000-0000", people: [{category: "adult", name: "Quim Prova", allergies: "Cacauets"}])
    connection = Booking.connection
    stored = %w[bookings attendees].flat_map { connection.select_rows("SELECT * FROM #{it}") }.flatten.join(" ")

    assert_includes stored, booking.id
    ["Dolors", "Quim", "Cacauets", "090-0000"].each { assert_not_includes stored, it }
    assert_equal ["Quim Prova", "Cacauets"], booking.attendees.sole.values_at(:name, :allergies)
  end

  test "the last person does not go without the products" do
    booking = held(adults: 2, aprons: 1)
    assert booking.take_out(booking.attendees.first)
    last = booking.pieces.grep(Attendee).sole
    assert_not booking.take_out(last)
    assert_equal %i[nobody_left], reasons(booking)
    assert_equal ["held", 2], [booking.reload.state, booking.pieces.size]

    assert booking.take_out(*booking.pieces)
    assert_equal "cancelled", booking.state
  end

  test "products can go one by one where no age is asked for, also when ages can come later" do
    @activity.update! most_adults: 0, most_minors: 0, most_infants: 0
    booking = booking(people: [], aprons: 2)
    assert booking.take_places
    @activity.reload.update! most_adults: nil
    assert booking.take_out(booking.products.first)
    assert_equal ["held", 1], [booking.state, booking.pieces.size]
  end

  test "what somebody else changed counts, also for a booking that was read before" do
    booking = held(adults: 2)
    as_read = -> { Booking.find(booking.id).tap { |old| [old.hold, old.attendees.load, old.products.load] } }

    old = as_read.call
    assert booking.take_out(booking.attendees.first)
    assert_not old.take_out(old.attendees.find { it.id == booking.attendees.first.id })

    confirming, cancelling = as_read.call, as_read.call
    assert booking.cancel
    @activity.reload.update! pay_later: %w[cash]
    assert_not confirming.confirm(way_to_pay: "cash")
    assert_not cancelling.cancel(by: members(:anna))
    assert_equal ["cancelled", nil], [booking.reload.state, booking.cancelled_by]
  end

  test "a person who waits in the list is not deleted" do
    @activity.update! places: 1
    held
    assert_not waiting.contact.destroy
  end

  test "a person with a pending booking is not deleted, and afterwards only the numbers stay" do
    @activity.update! asks: %w[allergies phone photos]
    booking = confirmed(phone: "090-0000-0000", people: [{category: "adult", name: "Dolors Prova", allergies: "Cacauets"}])
    contact = booking.contact
    assert_not contact.destroy
    assert_match(/Cancel·la-la primer/, contact.errors[:base].sole)

    travel_to @activity.ends_at
    assert contact.reload.destroy
    booking.reload
    assert_equal [nil, nil, nil, nil, 3000], [booking.contact, booking.name, booking.phone, booking.email_address, booking.total]
    assert_equal [nil, nil], booking.attendees.sole.values_at(:name, :allergies)
  end

  test "a person who was deleted gets no offer when the activity gets another date" do
    @activity.update! places: 1
    held
    forgotten = waiting
    travel_to @activity.ends_at
    look_for_unfinished_work
    assert forgotten.contact.destroy
    assert_equal ["cancelled", nil], [forgotten.reload.state, forgotten.name]

    @activity.reload.update! starts_at: 10.days.from_now, ends_at: 11.days.from_now, sign_up_closes_at: 9.days.from_now
    behind = waiting
    assert_equal "offered", behind.state
  end

  test "a person whose bookings were all given up can be deleted" do
    booking = held
    booking.cancel
    assert booking.contact.destroy
  end

  test "bookings go along when two contacts are joined" do
    booking = held
    Contact::Merge.new(contacts(:roger), booking.contact).call
    assert_equal contacts(:roger), booking.reload.contact
  end

  test "a booking of an invented activity is invented, and so is its person" do
    marks = -> { [it, it.contact, it.attendees.sole, it.products.sole].map(&:test_data).uniq }
    assert_equal [false], marks[held(aprons: 1)]
    @activity.update! test_data: true
    assert_equal [true], marks[held(aprons: 1)]
  end

  test "each refusal has its sentence in both languages" do
    %w[ca ja].each do |language|
      reasons = I18n.t("activerecord.errors.models.booking.attributes.base", locale: language).keys
      used = Rails.root.glob("app/models/{booking.rb,booking/*.rb,concerns/payable.rb}").flat_map { it.read.scan(/refuse\(:(\w+)\)|:base, :(\w+)/) }.flatten.compact.uniq
      assert_equal used.sort, reasons.map(&:to_s).sort
    end
  end
end
