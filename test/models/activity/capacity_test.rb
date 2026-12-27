require "test_helper"
require "support/edge_purges"
require "support/sample_bookings"

class Activity::CapacityTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include EdgePurges
  include SampleBookings

  setup { @activity = activities(:chestnuts) }

  test "held, offered and confirmed bookings take places, and the others do not" do
    @activity.update! places: 6
    confirmed adults: 2
    held
    lapsing = held
    lapsing.hold.update! due_at: 1.minute.ago
    lapsing.hold.carry_out
    held.cancel
    assert_equal 3, places_left

    last = held adults: 3
    waiting adults: 3
    assert_equal 0, places_left
    last.cancel
    assert_equal [%w[cancelled cancelled confirmed held lapsed offered], 0], [Booking.pluck(:state).sort, places_left]
  end

  test "without a number of places everybody fits" do
    @activity.update! places: nil
    held adults: 40

    assert_nil places_left
    assert_equal "places", @activity.reload.availability
  end

  test "an infant takes no place where infants do not count" do
    @activity.update! places: 2, bands_without_place: %w[infant]
    held adults: 2, infants: 3
    assert_equal 0, places_left
    held adults: 0, infants: 1

    @activity.update! bands_without_place: []
    assert_equal %i[full], refusal_of(booking(adults: 0, infants: 1))
  end

  test "an age has a limit of its own" do
    @activity.update! most_minors: 2
    held minors: 1
    assert_equal %i[full], refusal_of(booking(minors: 2))
    held minors: 1
    held adults: 3
  end

  test "an age without a price, or with a limit of 0, cannot be asked for" do
    rates(:chestnuts_infant).destroy!
    assert_equal %i[not_on_offer], refusal_of(booking(infants: 1))
    @activity.reload.update! most_minors: 0
    assert_equal %i[not_on_offer], refusal_of(booking(minors: 1))
    assert_equal %w[adult], @activity.bands_on_offer
  end

  test "an activity without prices takes all ages, for nothing" do
    dinner = open_dinner
    one = held activity: dinner, adults: 1, minors: 1, infants: 1

    assert_equal [0, true], [one.total, one.free?]
    assert one.confirm
    assert_nil one.way_to_pay
  end

  test "a product sells out while places remain" do
    held aprons: 7
    held aprons: 3
    assert_equal %i[full], refusal_of(booking(aprons: 1))
    held

    assert_equal 22, places_left
    @activity.rates.product.sole.update! stock: nil
    held aprons: 30
  end

  test "the page says when an activity that sells only products has few left, or none" do
    @activity.update! places: 1, most_adults: 0, most_minors: 0, most_infants: 0
    assert_equal "places", @activity.reload.availability

    buy = ->(number) { assert booking(people: [], aprons: number).take_places }
    buy.call 8
    assert_equal "few", @activity.reload.availability
    buy.call 2
    assert_equal "none", @activity.reload.availability

    @activity.rates.create! category: "product", name_ca: "Got", name_ja: "コップ", price: 100, stock: 10
    @activity.reload.follow_bookings
    assert_equal "places", @activity.reload.availability

    @activity.rates.product.each { it.update! stock: (it == rates(:chestnuts_apron)) ? nil : 0 }
    @activity.reload.follow_bookings
    assert_equal "places", @activity.reload.availability
  end

  test "a copy says from the beginning whether there is anything to book" do
    @activity.rates.product.sole.update! stock: 0
    @activity.reload.update! most_adults: 0, most_minors: 0, most_infants: 0
    assert_equal "none", @activity.duplicate(by: members(:anna), starts_at: 30.days.from_now).reload.availability

    @activity.rates.product.sole.update! stock: 10
    assert_equal "places", @activity.reload.duplicate(by: members(:anna), starts_at: 60.days.from_now).reload.availability
  end

  test "there is no place when no age can come and nothing is sold" do
    @activity.rates.product.destroy_all
    @activity.reload.update! most_adults: 0, most_minors: 0, most_infants: 0
    assert_equal "none", @activity.reload.availability
  end

  test "the product of another activity, or a price of an age as a product, is refused" do
    other = activities(:secret).rates.create!(category: "product", name_ca: "Got", name_ja: "コップ", price: 100)
    assert_equal %i[not_on_offer], refusal_of(booking(products_attributes: [{rate: other}]))
    assert_not booking(products_attributes: [{rate_id: rates(:chestnuts_infant).id}]).valid?
    assert_equal %i[not_on_offer], refusal_of(booking(products_attributes: [{rate: rates(:chestnuts_infant)}]))
  end

  test "nobody can ask for more than the whole activity has, not even in the list" do
    held adults: 20
    more = booking(adults: 26)

    assert_equal %i[too_many], refusal_of(more)
    assert_not more.wait
    assert_equal %i[too_many], reasons(more)
    assert_equal %i[full], refusal_of(booking(adults: 6))
  end

  test "a limit that is lowered below those who come leaves nothing and takes nobody out" do
    here = held adults: 5
    @activity.update! places: 3

    assert_equal [0, "none", "held"], [places_left, @activity.availability, here.reload.state]
    assert_equal %i[full], refusal_of(booking)
  end

  test "the page changes when few places are left and when none is, and is purged once each time" do
    @activity.update! places: 10
    held adults: 5
    EdgePurge.delete_all

    held adults: 2
    assert_equal "places", @activity.reload.availability
    assert_empty EdgePurge.all
    held
    assert_equal "few", @activity.reload.availability
    assert_equal @activity.purge_tags.sort, EdgePurge.pluck(:tag).sort

    EdgePurge.delete_all
    last = held
    assert_empty EdgePurge.all
    held
    assert_equal "none", @activity.reload.availability
    assert_equal @activity.purge_tags.sort, EdgePurge.pluck(:tag).sort

    EdgePurge.delete_all
    last.cancel
    assert_equal ["few", @activity.purge_tags.sort], [@activity.reload.availability, EdgePurge.pluck(:tag).sort]
  end

  test "few is a fifth of the places, and ten at most" do
    {4 => 1, 25 => 5, 60 => 10, 200 => 10}.each do |places, few|
      @activity.update!(places:)
      capacity = ->(taken) { Activity::Capacity.new(@activity, people: {"adult" => places - taken}, products: {}).availability }
      assert_equal %w[none few places], [capacity[0], capacity[few], capacity[few + 1]], places.to_s
    end
  end

  test "the page counts by the limits of each age when those are what runs out" do
    @activity.update! places: nil, most_adults: 5, most_minors: 5, most_infants: 0
    held adults: 5
    assert_equal ["places", 5], [@activity.reload.availability, Activity::Capacity.of(@activity).left_to_book]
    held adults: 0, minors: 4
    assert_equal "few", @activity.reload.availability

    @activity.update! places: 9, bands_without_place: %w[infant], most_infants: nil
    assert_equal "none", @activity.reload.availability
  end

  test "a product that somebody asked for stays, and the others can go" do
    held aprons: 1
    @activity.reload.rates_attributes = {"0" => {"id" => rates(:chestnuts_apron).id, "category" => "product"}}
    assert_not @activity.save
    assert_equal %i[ordered], @activity.errors.details[:rates].pluck(:error)

    @activity.reload.rates_attributes = {"0" => {"id" => rates(:chestnuts_infant).id, "category" => "infant"}}
    assert @activity.save
  end

  test "a product that somebody asked for does not become the price of an age" do
    rates(:chestnuts_infant).destroy!
    held aprons: 1
    @activity.reload.rates_attributes = {"0" => {"id" => rates(:chestnuts_apron).id, "category" => "infant", "price" => "100"}}
    assert_not @activity.save
    assert_equal %i[ordered], @activity.errors.details[:rates].pluck(:error)
  end

  test "the activities from before there were bookings say too when nothing is left" do
    @activity.update! most_adults: 0, most_minors: 0, most_infants: 0
    rates(:chestnuts_apron).update! stock: 0
    @activity.update_columns availability: "places"
    # The server writes these after the migrations.
    LegalText.where(purpose: %w[contact_phone bank_account]).delete_all
    require Rails.root.join("db/migrate/20261228180400_note_availability_of_activities")
    NoteAvailabilityOfActivities.new.up

    assert_equal ["none", "places"], [@activity.reload.availability, activities(:dinner).availability]
  end

  test "an activity with bookings is not deleted" do
    held.cancel

    assert_not @activity.reload.destroy
    assert_match(/hi ha inscripcions/, @activity.errors[:base].sole)
    assert Activity.exists?(@activity.id)
  end

  test "what the form asks and how the places count go along with a copy, and the bookings do not" do
    settings = {"asks" => %w[children phone], "bands_without_place" => %w[infant], "most_adults" => 9, "most_minors" => 1, "most_infants" => 0, "pay_later" => %w[cash transfer]}
    @activity.update! settings
    held adults: 9, phone: "090-0000-0000"
    assert_equal "few", @activity.reload.availability
    copy = @activity.duplicate(by: members(:anna), starts_at: "2127-10-31T15:00")

    assert_equal settings, copy.attributes.slice(*settings.keys)
    assert_empty copy.bookings
    assert_equal "places", copy.availability
  end

  test "a question, an age or a way to pay that does not exist is refused" do
    %i[asks bands_without_place pay_later].each do |name|
      assert_not @activity.reload.update(name => %w[anything])
      assert_equal [name], @activity.errors.attribute_names
    end
  end

  private

  def places_left = Activity::Capacity.of(@activity.reload).places_left

  def refusal_of(booking)
    assert_not booking.take_places
    reasons(booking)
  end

  def open_dinner
    activities(:dinner).tap { it.update! phase: "details", sign_up_opens_at: 1.day.ago }
  end
end
