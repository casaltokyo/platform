require "test_helper"

class HasSettingsTest < ActiveSupport::TestCase
  test "a row that a form takes away is a difference, whatever it says" do
    activity = activities(:chestnuts)
    activity.rates.to_a.first.mark_for_destruction
    assert_equal [:rates], activity.settings_unlike(Activity.find(activity.id))
  end

  test "a record that was refused and read again can be saved" do
    venue = venues(:hall)
    old = venue.settings_read
    Venue.find(venue.id).update! name_ca: "Una altra"
    assert_not venue.save_settings({name_ca: "Meva"}, read: old, by: members(:anna))
    venue.reload
    assert venue.save_settings({name_ca: "Meva"}, read: venue.settings_read, by: members(:anna))
    assert_nil venue.saved_meanwhile
  end

  test "the order of the rows is no difference" do
    activity = activities(:chestnuts)
    activity.association(:rates).target = activity.rates.to_a.reverse
    assert_operator activity.rates.size, :>, 1
    assert_empty activity.settings_unlike(Activity.find(activity.id))
  end
end
