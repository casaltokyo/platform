require "test_helper"
require "support/photo_refusals"
require "support/sample_photos"

class GalleryTest < ActiveSupport::TestCase
  include PhotoRefusals
  include SamplePhotos

  setup do
    everybody_allows_photos
    @walk, @anna = activities(:walk), members(:anna)
    @album = albums(:passejada)
    with_original photos(:path)
  end

  test "the sizes of a photo that is picked get the logo and the credit, and the original stays as it is" do
    photo = ready_photo(draw(1000, 700), album: @album)
    before, original = photo.web_versions.to_h { [it.name, it.key] }, photo.original.download
    assert_nil photo.mark
    assert_equal 0, yellow_in_corner(photo, "thumbnail")

    perform_enqueued_jobs { pick photo }
    photo.reload
    assert_equal "Foto: Dolors Prova", photo.mark
    photo.web_versions.map(&:name).each { |name| assert_operator yellow_in_corner(photo, name), :>, 20, name }
    assert_equal before.keys.sort, photo.web_versions.map(&:name).sort
    assert_empty before.values & keys_of(photo)
    before.each_value do |key|
      assert_not on_disk(key)
      assert_not_includes Fake::R2Gateway.files.keys, key
      assert_includes EdgePurge.pluck(:tag) + StoredFile.where(key:).pluck(:state), StoredFile.edge_tag_of(key)
    end
    assert_equal original, photo.original.download

    perform_enqueued_jobs { @album.reload.pick([], offered: [photo.id], photographer: "Dolors Prova") }
    assert_equal [nil, 0], photo.reload.then { [it.mark, yellow_in_corner(it, "thumbnail")] }
  end

  test "the credit is that of the photo or else that of the album, and a change of either makes the sizes again" do
    first, second = Array.new(2) { ready_photo(album: @album) }
    perform_enqueued_jobs do
      pick first, second
      first.reload.update! photographer: "  Pau  Inventat "
    end
    assert_equal ["Foto: Pau Inventat", "Foto: Dolors Prova"], [first, second].map { it.reload.mark }

    before = keys_of(first)
    perform_enqueued_jobs { pick first, second, photographer: "" }
    assert_equal ["Foto: Pau Inventat", "Casal Català Tokyo"], [first, second].map { it.reload.mark }
    assert_equal before, keys_of(first)
  end

  test "a photo stays on the site while its sizes are made again, also when that fails" do
    photo = ready_photo(album: @album)
    before = keys_of(photo)
    pick photo

    assert_equal [true, true], photo.reload.then { [it.pending?, it.ready?] }
    stub_const(Photo::Mark, :LOGO, "none.png") { photo.carry_out }
    assert_equal before.sort, [*photo.reload.page_versions, photo.web_versions.find { it.social? && !it.waiting }].map(&:key).sort
    assert before.all? { on_disk it }

    travel 2.minutes
    photo.carry_out
    assert_equal "Foto: Dolors Prova", photo.reload.mark
    assert_empty photo.web_versions.select(&:waiting)
  end

  test "a worker that had begun with the credit of before does not have the last word" do
    photo = ready_photo(album: @album)
    pick photo
    worker = Photo.find(photo.id).tap(&:claim)
    worker.send :work
    pick photo, photographer: "Pau Inventat"
    worker.finish
    assert_nil photo.reload.mark

    photo.carry_out
    assert_equal "Foto: Pau Inventat", photo.reload.mark
  end

  test "what is picked is not public until it is published, and what is added later waits for the next time" do
    first, second = Array.new(2) { ready_photo(album: @album) }
    perform_enqueued_jobs { pick first }
    assert_equal [photos(:path)], @album.shown_photos.to_a

    assert publish(first)
    assert_equal [photos(:path), first], @album.shown_photos.to_a
    perform_enqueued_jobs { pick first, second }
    assert_equal [photos(:path), first], @album.shown_photos.to_a

    perform_enqueued_jobs { @album.reload.pick([second.id], offered: [first.id, second.id], photographer: "Dolors Prova") }
    assert_equal [photos(:path)], @album.shown_photos.to_a
    assert_nil first.reload.published_at
    # Those that were not on the page of the member stay as they were.
    assert photos(:path).reload.in_gallery
  end

  test "a photo that somebody who refused could be in waits until a member has looked" do
    @walk.album.withdraw
    refusal = refuse
    assert_not publish(photos(:path))
    assert_empty @album.shown_photos

    PhotoCheck.pass @walk, photos(:path), ["PhotoRefusal/#{refusal.id}"], by: @anna
    assert publish(photos(:path))
    assert_equal [@anna, [photos(:path)]], [@album.reload.published_by, @album.shown_photos.to_a]
  end

  test "a gallery is not published while visitors cannot open the page of the activity" do
    @album.withdraw
    @walk.update! hidden_at: Time.current
    assert_not publish(photos(:path))
  end

  test "a deleted activity leaves its photos in their album, without a gallery" do
    @walk.recap.destroy!
    assert @walk.reload.destroy
    assert_equal [nil, nil], @album.reload.then { [it.activity_id, it.published_at] }
    assert_equal [false, nil], photos(:path).reload.then { [it.in_gallery, it.published_at] }
  end

  test "the address of the picture for social networks leads to the new one when it is made again" do
    photo = ready_photo(album: @album)
    keys = [photo.web_versions.find(&:social?).key]
    2.times do |time|
      perform_enqueued_jobs { pick photo, photographer: "Persona #{time}" }
      photo.reload
      keys.each { assert_equal photo, Photo::WebVersion.with_former_key(it)&.photo }
      keys << photo.web_versions.find(&:social?).key
    end
    assert_nil Photo::WebVersion.with_former_key("none")
  end

  private

  def pick(*photos, photographer: "Dolors Prova") = assert(@album.reload.pick(photos.map(&:id), offered: photos.map(&:id), photographer:))
  def publish(*photos) = @album.reload.publish(photo_ids: photos.map(&:id), by: @anna)

  # The logo is yellow, and nothing that the tests draw is.
  def yellow_in_corner(photo, name)
    picture = picture_of(photo.web_versions.find { it.name == name })
    corner = picture.crop(0, (picture.height * 0.75).floor, picture.width, picture.height - (picture.height * 0.75).floor)
    red, green, blue = corner.bandsplit
    ((red > 200) & (green > 140) & (blue < 110)).avg * corner.width * corner.height / 255
  end
end
