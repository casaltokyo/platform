require "test_helper"
require "support/sample_bookings"
require "support/sample_conversations"

class ContactCleanupTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleBookings
  include SampleConversations

  setup do
    LegalText.write_missing
    Part.where(name: Part::OPEN_THE_SITE).update_all switched_on_at: Time.current
    @started = Time.current
  end

  test "it runs once the site has been open to everybody for a year, and then once a year" do
    Part[:mail_to_everybody].update! switched_on_at: 1.month.from_now
    assert_equal [false, true], [@started + 1.year + 1.day, @started + 1.year + 1.month + 2.days].map { ran_at? it }
    assert_equal [false, true], [@started + 2.years + 1.month, @started + 2.years + 1.month + 4.days].map { ran_at? it }
  end

  test "it does not run while the site is closed" do
    Part[:public_site].switch_off
    assert_not ran_at?(@started + 5.years)
  end

  test "somebody of whom nothing was heard for three years is deleted, and what they paid and refused stays" do
    @merce = lone "vella@example.com"
    booking = on_a_day(1.month.from_now) { confirmed(contact: @merce, name: "Vella Prova", email_address: @merce.email_address) }
    look_for_unfinished_work
    booking.payments.create! accepts: [], amount: 1500, way: "cash", status: "succeeded", state: "done", received_at: 1.day.ago, received_by: members(:anna), due_at: Time.current
    @merce.photo_refusals.create! name: "Vella Prova", source: "photo_page", email_address: @merce.email_address

    travel_to booking.activity.ends_at + 3.years - 1.day
    assert_not_includes inactive, @merce
    travel 2.days
    assert_includes inactive, @merce
    clean

    assert_not Contact.exists?(@merce.id)
    assert_equal "Vella Prova · vella@example.com", Payment.find_by!(payable: booking).payer
    back = Contact.for("vella@example.com", name: "Vella Prova")
    assert_predicate back, :refuses_photos?
  end

  test "who receives the newsletter stays, and who left it yesterday does not count as heard of" do
    reader, left = %w[a b].map { |name| lone("#{name}@example.com").tap { |contact| contact.subscriptions.create! subject: "general", source: "site" } }
    travel_to 5.years.from_now
    left.leave_newsletter because: :asked
    travel 1.day

    assert_equal [false, true], [reader, left].map { inactive.include? it }
    clean
    assert_equal ["b@example.com"], Subscription.where(contact: nil).pluck(:left_address)
  end

  test "a message, a new sign-up or the wait for an answer keeps somebody" do
    wrote, came = %w[c d].map { lone "#{it}@example.com" }
    travel_to 2.years.from_now
    conversation from: wrote
    travel_to 18.months.from_now
    booking contact: came, email_address: came.email_address
    assert held(contact: came, email_address: came.email_address)

    assert_empty inactive & [wrote, came]
  end

  test "each sign of the last three years keeps somebody by itself, and not once it is older" do
    signs = {
      sale: ->(who) { PastSale.create! contact: who, kind: "shop", title: "Samarreta", sold_at: Time.current },
      paid: ->(who) { PastSale.create!(contact: who, kind: "shop", title: "Samarreta", sold_at: 5.years.ago).payments.create! accepts: [], amount: 100, way: "old_site", status: "succeeded", state: "done", received_at: Time.current, due_at: Time.current },
      paid_back: ->(who) { Reimbursement.create!(contact: who).update_columns state: "paid", paid_on: Date.current },
      lessons: ->(who) { LessonPack.of(pack_offers(:private_10), contact: who, teacher: contacts(:roger), language: "ca", offered_by: members(:anna)).tap(&:save!).update_columns state: "cancelled", created_at: 5.years.ago, expires_on: Date.current },
      link: ->(who) { who.links_to_tasks.create! task: "lessons", person: "Vella Prova", expires_at: 1.minute.from_now, added_by: members(:anna) }
    }
    people = signs.keys.index_with { lone "#{it}@example.com" }
    travel_to 6.years.from_now
    assert_equal people.values.to_set, inactive.to_set & people.values
    signs.each { |name, sign| sign.call people[name] }
    LessonPack::Message.update_all state: "done"

    assert_empty people.select { |_, who| inactive.include? who }.keys
    travel 3.years + 1.day
    assert_equal people.keys, people.select { |_, who| inactive.include? who }.keys
  end

  test "neither the board nor a family with children leaves by itself" do
    member = members(:anna).contact
    travel_to 10.years.from_now

    assert_empty inactive & [member, contacts(:merce), contacts(:jordi)]
    families(:patufet).children.each(&:destroy!)
    assert_includes inactive, contacts(:jordi)
  end

  private

  def lone(address) = Contact.for(address, name: "Vella Prova", language: "ca")
  def inactive = Contact.inactive_since(3.years.ago)
  def clean = ContactCleanup.run

  def ran_at?(time)
    travel_to time
    assert_difference(-> { ContactCleanup.count }, 1) { clean }
    true
  rescue Minitest::Assertion
    false
  end

  def on_a_day(time)
    activities(:chestnuts).update! starts_at: time, ends_at: time + 3.hours, sign_up_closes_at: time - 1.day
    yield
  end
end
