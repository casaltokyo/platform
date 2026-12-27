require "test_helper"
require "support/sample_photos"

class PhotosTest < ActionDispatch::IntegrationTest
  include SamplePhotos

  STREAM = {"Accept" => "text/vnd.turbo-stream.html"}

  setup do
    without_other_photos
    sign_in members(:anna)
    @album = albums(:castanyada)
  end

  test "the workspace of photos is for members" do
    sign_in identities(:carla)

    [gestio_albums_path, gestio_album_path(@album), gestio_photo_choices_path, gestio_photo_choice_path(@album), gestio_photo_thumbnails_path].each do |path|
      get path
      assert_response :not_found
    end
  end

  test "an album is created, renamed and deleted with its photos" do
    post gestio_albums_path, params: {album: {name: "  Sant   Jordi "}}
    album = Album.find_by!(name: "Sant Jordi")
    assert_redirected_to gestio_album_path(album)

    patch gestio_album_path(album), params: {album: {name: "Sant Jordi 2027"}}
    follow_redirect!
    assert_select "h1", "Sant Jordi 2027"
    assert_select "form[data-turbo-confirm*='Sant Jordi 2027']"

    ready_photo(album:)
    perform_enqueued_jobs { delete gestio_album_path(album) }
    follow_redirect!
    assert_select "[role=status]", "L'àlbum «Sant Jordi 2027» està esborrat."
    assert_empty Photo.all
    assert_empty Fake::R2Gateway.files
  end

  test "an album without a name is refused, and the page keeps the old one" do
    post gestio_albums_path, params: {album: {name: " "}}
    assert_response :unprocessable_content
    assert_select "[role=alert] li", "L'àlbum ha de tenir un nom."

    patch gestio_album_path(@album), params: {album: {name: ""}}
    assert_response :unprocessable_content
    assert_select "h1", @album.name
  end

  test "the list shows the first photo of each album and how many it has" do
    first = ready_photo(description_ca: "La primera")
    ready_photo
    get gestio_albums_path

    assert_select "#album_#{@album.id}" do
      assert_select "img[alt='La primera'][src='#{first.address(:thumbnail)}']"
      assert_select "span", "2 fotos"
    end
  end

  test "of several pictures the good ones stay, and each refusal says why" do
    pictures = [draw(60, 40), with_ending(".NEF", "MM\x00*NIKON".b), draw(60, 40)].map { fixture(it) }
    post gestio_album_photos_path(@album), params: {pictures:}

    follow_redirect!
    assert_equal 2, @album.photos.count
    assert_select "[role=status]", "S'han pujat 2 fotos."
    assert_select "[role=alert]", /\A«.*\.NEF» és un fitxer RAW/
    assert_select "#photos > li", 2
  end

  test "a picture sent by itself is added to the page, or its refusal is" do
    post gestio_album_photos_path(@album), params: {pictures: [fixture(draw(60, 40))], list: "photos", choosing: "false"}, headers: STREAM
    assert_select "turbo-stream[action=append][target=photos] li#photo_#{Photo.sole.id}"

    post gestio_album_photos_path(@album), params: {pictures: [fixture(with_ending(".gif", "GIF89a"))], list: "photos", choosing: "false"}, headers: STREAM
    assert_select "turbo-stream[action=append][target=photos_refused] li", /JPEG, PNG, WebP o HEIC/

    post gestio_album_photos_path(@album), params: {pictures: [fixture(draw(60, 40))], list: "photos\"><b>", choosing: "false"}, headers: STREAM
    assert_select "turbo-stream[action=append][target=photosb]"
  end

  test "both descriptions are saved, and the album says which photos lack one" do
    photo = new_photo
    get gestio_album_path(@album)
    assert_select "#photo_#{photo.id}", /Falta la descripció\s*\z/

    patch gestio_album_photo_path(@album, photo), params: {photo: {description_ca: "Panellets", description_ja: ""}}
    follow_redirect!
    assert_select "#photo_#{photo.id}", /Falta la descripció en japonès/

    patch gestio_album_photo_path(@album, photo), params: {photo: {description_ca: "Panellets", description_ja: "お菓子"}}
    assert_equal ["Panellets", "お菓子"], photo.reload.values_at(:description_ca, :description_ja)

    patch gestio_album_photo_path(@album, photo), params: {photo: {description_ca: "a" * 501}}
    assert_response :unprocessable_content
    assert_select "[role=alert] li", "La descripció en català no pot passar de 500 lletres."
  end

  test "a photo is deleted after a confirmation" do
    photo = ready_photo
    get edit_gestio_album_photo_path(@album, photo)
    assert_select "form[data-turbo-confirm][action='#{gestio_album_photo_path(@album, photo)}'] input[value=delete]"

    get css_select("a[target=_blank]").sole["href"]
    assert_equal photo.original.download, response.body.b

    delete gestio_album_photo_path(@album, photo)
    assert_redirected_to gestio_album_path(@album)
    assert_not Photo.exists?(photo.id)
  end

  test "the page gets the pictures that are ready, and not the others" do
    ready, waiting = ready_photo, new_photo
    get gestio_photo_thumbnails_path(ids: [ready.id, waiting.id]), headers: STREAM

    assert_select "turbo-stream", 1
    assert_select "turbo-stream[action=replace][targets=\"[data-photo='#{ready.id}']\"] img[src='#{ready.address(:thumbnail)}']"
  end

  test "a photo that failed says so and stops being asked for" do
    failed = new_photo
    failed.update! state: "failed"

    get gestio_photo_thumbnails_path(ids: [failed.id]), headers: STREAM
    assert_select "turbo-stream", text: /No s'ha pogut preparar/, count: 1
    assert_select "[data-photo-progress-target=waiting]", 0
  end

  test "a photo whose copy failed says so, and is asked for until it is ready" do
    Fake::R2Gateway.fail_with ApplicationGateway::Refused.new("No")
    photo = ready_photo
    get gestio_album_path(@album)
    assert_select "#photo_#{photo.id} [data-photo-progress-target=waiting]", /No s'ha pogut preparar/
    get gestio_photo_thumbnails_path(ids: [photo.id]), headers: STREAM
    assert_select "turbo-stream [data-photo-progress-target=waiting]", text: /No s'ha pogut preparar/, count: 1

    Fake::R2Gateway.fail_with nil
    perform_enqueued_jobs { Incident.unsolved.sole.try_again }
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    get gestio_photo_thumbnails_path(ids: [photo.id]), headers: STREAM
    assert_select "turbo-stream img", 1
  end

  test "the picker offers no photo that is held back, and does not count it" do
    offered = ready_photo
    held = new_photo(held_at: Time.current)

    get gestio_photo_choices_path
    assert_select "#album_#{@album.id} span", "1 foto"
    get gestio_photo_choice_path(@album), headers: {"Turbo-Frame" => "poster_choices"}
    assert_select "turbo-frame#poster_choices input[type=checkbox][value='#{offered.id}']"
    assert_select "input[value='#{held.id}']", 0
  end

  private

  def fixture(path) = Rack::Test::UploadedFile.new(path)
end
