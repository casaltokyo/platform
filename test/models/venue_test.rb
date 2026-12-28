require "test_helper"

class VenueTest < ActiveSupport::TestCase
  test "both maps look for the Japanese address" do
    venue = venues(:hall)

    assert_equal ["www.google.com", "maps.apple.com"], [venue.google_maps_url, venue.apple_maps_url].map { URI(it).host }
    [[venue.google_maps_url, "query"], [venue.apple_maps_url, "q"]].each do |url, parameter|
      assert_equal venue.address, URI.decode_www_form(URI(url).query).to_h[parameter]
    end
  end

  test "a note is in both languages or in none" do
    assert_not venues(:hall).update(meeting_point_ja: "")
    assert_not venues(:hall).reload.update(station_ca: "")
    assert venues(:hall).reload.update(meeting_point_ca: "", meeting_point_ja: "")
  end

  test "a venue with activities stays" do
    assert_not venues(:hall).destroy
    activities(:castells, :chestnuts).each { it.update! venue: nil }
    assert venues(:hall).reload.destroy
  end
end
