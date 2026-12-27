require "test_helper"
require "support/sample_photos"

class PublicFilesTest < ActionDispatch::IntegrationTest
  include SamplePhotos

  test "browsers keep a picture for one day and no longer, as R2 tells them" do
    photo = ready_photo
    get photo.address(:thumbnail)

    assert_response :success
    assert_equal "image/webp", response.media_type
    assert_equal 1.day, response.cache_control[:max_age].to_i
    assert response.cache_control[:public]
    assert_empty response.cookies
    in_r2 = Fake::R2Gateway.files.fetch(photo.web_versions.find(&:thumbnail?).file.key)
    assert_equal in_r2[:headers]["Cache-Control"].split(", ").sort, response.headers["cache-control"].split(", ").sort
    assert_equal in_r2[:content], response.body.b
  end

  test "a deleted picture is gone in every size, and a private file is not here" do
    photo = ready_photo
    addresses = %i[thumbnail social].map { photo.address it }
    get "/fitxers-publics/#{photo.original.key}"
    assert_response :not_found

    perform_enqueued_jobs { photo.destroy! }

    addresses.each do |address|
      get address
      assert_response :not_found
    end
  end
end
