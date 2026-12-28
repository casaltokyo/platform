require "test_helper"
require "support/sample_photos"

class GrantSampleTest < ActiveSupport::TestCase
  include SamplePhotos

  setup do
    PhotoRefusal.delete_all
    Child.update_all photos_allowed: true
    @activity = activities(:walk)
    @sample = GrantSample.of(@activity)
  end

  test "an activity has one sample, however many times it is asked for" do
    assert_equal @sample, GrantSample.of(@activity)
  end

  test "it keeps the photos in their order, and none that is held back or deleted" do
    held = new_photo(held_at: Time.current)
    @sample.update! photo_ids: ["", photos(:hill).id, held.id, photos(:poster).id]
    assert_equal photos(:hill, :poster), @sample.reload.photos.to_a

    photos(:hill).update_columns held_at: Time.current
    assert_equal [photos(:poster)], @sample.photos.to_a
  end

  test "a photo waits as long as somebody who does not want to appear was not looked for in it" do
    @sample.update! photo_ids: [photos(:hill).id]
    assert_equal [false], @sample.checks.map(&:needed?)

    refusal = PhotoRefusal.create!(name: "Dolors Prova", source: "message")
    assert_equal [true], @sample.checks.map(&:needed?)
    PhotoCheck.pass @activity, photos(:hill), ["PhotoRefusal/#{refusal.id}"], by: members(:anna)
    assert_equal [false], @sample.checks.map(&:needed?)
    PhotoRefusal.create! name: "Pere Prova", source: "message"
    assert_equal [true], @sample.checks.map(&:needed?)
  end

  test "more photos than the most are refused" do
    @sample.photo_ids = Array.new(GrantSample::MOST) { photos(:hill).dup.tap { |photo| photo.save!(validate: false) }.id }
    assert_predicate @sample, :valid?
    @sample.photo_ids += [photos(:poster).id]
    assert_not @sample.valid?
  end
end
