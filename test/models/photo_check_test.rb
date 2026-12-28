require "test_helper"
require "support/photo_refusals"
require "support/query_count"
require "support/sample_bookings"

class PhotoCheckTest < ActiveSupport::TestCase
  include PhotoRefusals
  include QueryCount
  include SampleBookings

  setup do
    everybody_allows_photos
    only_paid_later
    @activity, @walk, @anna = activities(:chestnuts), activities(:walk), members(:anna)
  end

  test "a child of the census that was typed by hand under the address of the family is asked about" do
    children(:pau).update! photos_allowed: false
    @activity.update! asks: %w[children]
    confirmed(people: [{category: "adult", name: "Mercè"}, {category: "minor", name: "Paulet", age: 7}], email_address: families(:patufet).contacts.first.email_address)
    photo = taken_there(photos(:poster))

    assert_includes missing([photo], @activity).sole.missing.map(&:key), "Child/#{children(:pau).id}"
  end

  test "a child without an answer counts as a no, in the census and in the booking" do
    children(:pau).update! photos_allowed: nil
    @activity.update! asks: %w[children]
    confirmed(people: [{category: "minor", name: "Nil", age: 7}])
    photo = taken_there(photos(:poster))
    assert_equal %w[Nil], missing([photo], @activity).sole.missing.map(&:name)
    photo.update_columns created_at: @activity.starts_at - 1.day
    assert_equal ["Nil", "Pau Inventat"], missing([photo], @activity).sole.missing.map(&:name)
  end

  test "a photo of the album of an activity is of that one, wherever it is used" do
    refuse
    assert_equal [@walk], missing([photos(:path)], @activity).map(&:activity)
    assert_equal [@walk], missing([photos(:path), photos(:poster)]).map(&:activity)
    assert_equal [@activity], missing([photos(:poster)], @activity).map(&:activity)
  end

  test "all the photos of a gallery are asked about with the queries of one" do
    refuse
    photos = Array.new(5) { photos(:path).dup.tap { |photo| photo.save!(validate: false) } }
    one = queries { assert_equal 1, missing(Photo.where(id: photos.first).to_a).size }
    all = queries { assert_equal 5, missing(Photo.where(id: photos).to_a).size }
    assert_equal one, all
  end

  test "a text of an activity with a photo or a video waits, and the import does not" do
    refusal = refuse
    [{kind: "picture", photo_id: photos(:hill).id, size: "wide"}, {kind: "video", site_file_id: site_files(:film).id}, {kind: "video", link: "https://youtu.be/abcdefghijk"}].each do |block|
      edition = draft(@walk, block)
      assert_not edition.publish(by: @anna), block.inspect
      assert edition.errors.of_kind?(:base, :people)

      check = edition.missing_photo_checks.sole
      assert_equal %w[Dolors\ Prova], check.missing.map(&:name)
      PhotoCheck.pass @walk, check.shown, ["PhotoRefusal/#{refusal.id}"], by: @anna
      assert Edition.find(edition.id).publish(by: @anna)
    end
    assert draft(@walk, {kind: "picture", photo_id: photos(:sun).id, size: "wide"}).publish(by: nil)
  end

  test "a video that is somewhere else can be of any day, also when the activity had bookings" do
    refusal = refuse
    @activity.update! asks: %w[photos]
    confirmed(people: [{category: "adult", name: "Mercè", photos_allowed: true}])
    @activity.update_columns starts_at: 2.days.ago, ends_at: 1.day.ago
    video = ->(**block) { draft(@activity, {kind: "video", **block}).missing_photo_checks }
    assert_empty video.call(site_file_id: site_files(:film).tap { it.update_columns created_at: Time.current }.id)
    assert_equal [refusal], video.call(link: "https://youtu.be/abcdefghijk").sole.missing.map(&:record)
  end

  test "what visitors see already is not asked about for a change of the words" do
    block = {kind: "picture", photo_id: photos(:hill).id, size: "wide"}
    assert draft(@walk, block).publish(by: @anna)
    refuse
    assert draft(@walk, block, title: "Un altre títol").publish(by: @anna)
    assert_not draft(@walk, {**block, photo_id: photos(:sun).id}).publish(by: @anna)
  end

  test "a text that is live before anybody can open its page is asked about again" do
    dinner = activities(:dinner)
    dinner.update_columns phase: "tentative", announced_at: nil
    assert draft(dinner, {kind: "picture", photo_id: photos(:hill).id, size: "wide"}).publish(by: @anna)
    refuse
    dinner = Activity.find(dinner.id)
    assert_not dinner.enter("save_the_date", by: @anna)
    assert dinner.errors.of_kind?(:phase, :people)
  end

  test "a photo that is held back is asked about before the text that will show it" do
    refuse
    photos(:hill).update_columns held_at: Time.current
    edition = draft(@walk, {kind: "picture", photo_id: photos(:hill).id, size: "wide"})
    assert_not edition.publish(by: @anna)
    assert_equal [photos(:hill)], edition.missing_photo_checks.map(&:photo)
  end

  test "without anybody to look for there is no step more" do
    assert draft(@walk, {kind: "picture", photo_id: photos(:hill).id, size: "wide"}).publish(by: @anna)
    assert_empty PhotoCheck.all
  end

  test "a post asks about the photos of the activity whose report it is, and about those of any gallery" do
    refuse
    post = posts(:only_catalan)
    block = {kind: "gallery", photo_ids: [photos(:hill).id], layout: "whole"}
    assert draft(post, block).publish(by: @anna)
    assert_not draft(post, {**block, photo_ids: [photos(:path).id]}).publish(by: @anna)

    recaps(:walk).update! post: post
    assert_not draft(Post.find(post.id), {**block, photo_ids: [photos(:sun).id]}).publish(by: @anna)
  end

  test "an activity does not enter a phase with a photo that nobody has looked at" do
    refuse
    dinner = activities(:dinner)
    draft(dinner, {kind: "picture", photo_id: photos(:hill).id, size: "wide"})
    dinner = Activity.find(dinner.id)

    assert_not dinner.enter("details", by: @anna, seen: dinner.first_text_mark)
    assert dinner.errors.of_kind?(:phase, :people)
    assert_equal "save_the_date", dinner.reload.phase
  end

  test "a photo of a gallery is a poster only once somebody has looked" do
    post = posts(:calcotada)
    post.update! poster_id: photos(:hill).id
    refusal = refuse
    post.update! poster_id: photos(:sun).id
    assert_not post.update(poster_id: photos(:path).id)
    PhotoCheck.pass @walk, photos(:path), ["PhotoRefusal/#{refusal.id}"], by: @anna
    assert post.update(poster_id: photos(:path).id)
  end

  test "a copy of a post asks about the poster that it brings from a gallery" do
    post = posts(:calcotada)
    post.update! poster_id: photos(:path).id
    refuse
    copy = post.duplicate(by: @anna)
    text = copy.newest_edition("ca")
    assert_not text.publish(by: @anna)
    assert_equal [photos(:path)], text.missing_photo_checks.map(&:photo)
  end

  test "an issue is not sent when somebody refused after it was approved" do
    issue = newsletter_issues(:autumn)
    draft(issue, {kind: "picture", photo_id: photos(:path).id, size: "wide"}).publish(by: @anna)
    assert_not_includes NewsletterIssue.find(issue.id).obstacles, :people_ca
    refuse
    assert_includes NewsletterIssue.find(issue.id).obstacles, :people_ca
  end

  private

  def missing(photos, activity = nil) = PhotoCheck.missing(photos, activity:)
  def taken_there(photo) = photo.tap { it.update_columns created_at: @activity.starts_at }

  def draft(owner, block, title: "Un títol")
    owner = owner.class.find(owner.id)
    owner.save_draft("ca", seen: owner.newest_edition("ca").mark, by: @anna, title:, blocks: [block])
  end
end
