require "test_helper"

class PackOfferTest < ActiveSupport::TestCase
  test "a pack is too long a contract only above 50,000 yen and two months at once, and the message says why" do
    {[55_000, 13] => false, [50_001, 9] => false, [50_000, 13] => true, [55_000, 8] => true}.each do |(price, weeks), allowed|
      pack = PackOffer.new(name_ca: "Paquet", name_ja: "パック", lesson_count: 12, price:, weeks:)

      assert_equal allowed, pack.valid?, [price, weeks].to_s
      assert_match(/més de 50\.000 ¥ que duren més de dos mesos/, pack.errors[:base].sole) unless allowed
    end
  end

  test "one that is not on sale can be kept as it is" do
    assert PackOffer.new(name_ca: "Paquet", name_ja: "パック", lesson_count: 12, price: 55_000, weeks: 13, on_sale: false).valid?
  end

  test "it lasts one week for each lesson, unless the board gives other weeks" do
    pack = ->(**weeks) { PackOffer.create!(name_ca: "Paquet", name_ja: "パック", price: 20_000, **weeks) }
    travel_to Date.new(2027, 3, 1)

    assert_equal [Date.new(2027, 4, 5), Date.new(2027, 5, 10)], [5, 10].map { pack[lesson_count: it].expires_on }
    assert_equal Date.new(2027, 4, 19), pack[lesson_count: 5, weeks: 7].expires_on
  end
end
