require "test_helper"
require "support/sample_photos"

class HeldAlbumsTest < ActionDispatch::IntegrationTest
  include SamplePhotos

  setup do
    without_other_photos
    sign_in members(:anna)
    @album = albums(:castanyada)
    @kept, @refused = Array.new(2) { ready_photo(draw(1000, 600), held_at: Time.current) }
  end

  test "a member sees the photos that wait, small, and which albums have them" do
    get gestio_held_albums_path
    assert_select "main li", 1
    assert_select "main li a[href='#{gestio_held_album_path(@album)}']", /2 fotos/

    get gestio_held_album_path(@album)
    assert_select "main li img", 2
    assert_select "main li img[src='#{private_file_path(@kept.preview.attachment)}']"
    get private_file_path(@kept.preview.attachment)
    assert_equal [800, 480], Vips::Image.new_from_buffer(response.body, "").size
    assert_equal "no-store", response.headers["cache-control"]

    get gestio_album_path(@album)
    assert_select "main a[href='#{gestio_held_album_path(@album)}']"
    assert_select "#photos li", {text: "Pendent de revisar", count: 2}
  end

  test "the marked photos go, the others get their sizes, and one that came meanwhile still waits" do
    get gestio_held_album_path(@album)
    later = ready_photo(held_at: Time.current)
    perform_enqueued_jobs { patch gestio_held_album_path(@album), params: {shown: css_select("input[name='shown[]']").pluck("value"), refused: [@refused.id]} }

    assert_redirected_to gestio_held_albums_path
    assert_equal [@kept, later].map(&:id).sort, @album.photos.ids.sort
    assert_equal [true, false], [@kept.reload.ready?, @kept.preview.attached?]
    assert_equal [later], Photo.held
    follow_redirect!
    assert_select "[role=status]", "«#{@album.name}» ja està mirat."
  end

  test "a photo that another member let through meanwhile goes when this one refuses it" do
    perform_enqueued_jobs do
      patch gestio_held_album_path(@album), params: {shown: [@kept.id, @refused.id]}
      patch gestio_held_album_path(@album), params: {shown: [@kept.id, @refused.id], refused: [@refused.id]}
    end

    assert_equal [@kept], @album.photos.reload.to_a
    get gestio_held_album_path(@album)
    assert_select "main", /ja està mirat/
  end

  test "a visitor gets the text without the gallery that waits, and the gallery once it is looked through" do
    text = {title: "Una sortida", blocks: [{kind: "text", body: "<p>Vam pujar</p>"}, {kind: "gallery", photo_ids: [@kept.id, @refused.id]}]}
    posts(:calcotada).then { |post| post.save_draft("ca", seen: post.newest_edition("ca").mark, by: members(:anna), **text).publish(by: members(:anna)) }
    reset!

    get posts(:calcotada).path
    assert_select "main", /Vam pujar/
    assert_select "main img", 0
    assert_no_match(/#{@kept.id}/, response.body)
    get private_file_path(@kept.original.attachment)
    assert_response :not_found

    perform_enqueued_jobs { @album.look_through shown: [@kept.id, @refused.id], refused: [@refused.id] }
    get posts(:calcotada).path
    assert_select "main img[src='#{@kept.reload.address(:medium)}']", 1
    assert_select "main img", 1
  end

  test "whoever is not of the board sees no preview" do
    sign_in identities(:carla)
    get private_file_path(@kept.preview.attachment)
    assert_response :not_found
  end
end
