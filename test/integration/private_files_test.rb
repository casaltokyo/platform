require "test_helper"
require "support/sample_photos"

class PrivateFilesTest < ActionDispatch::IntegrationTest
  include SamplePhotos

  test "no address of Active Storage serves a file" do
    assert_not_empty Rails.application.routes.routes
    assert_empty Rails.application.routes.routes.map { it.path.spec.to_s }.grep(/active_storage/)

    file = original
    ["blobs/redirect/#{file.signed_id}/#{file.filename}", "blobs/proxy/#{file.signed_id}/#{file.filename}", "disk/#{file.key}/#{file.filename}"].each do |path|
      get "/rails/active_storage/#{path}"
      assert_response :not_found
    end
  end

  test "a member opens a picture in the browser, and nobody stores it" do
    sign_in members(:anna)
    file = original
    get private_file_path(file)

    assert_response :success
    assert_equal file.download, response.body.b
    assert_equal "image/jpeg", response.media_type
    assert_match(/\Ainline;/, response.headers["content-disposition"])
    assert_equal ["no-store", "nosniff"], response.headers.values_at("cache-control", "x-content-type-options")
  end

  test "nobody else is told that the file exists" do
    unknown = answer_for "00000000-0000-7000-8000-000000000000"
    assert_equal 404, unknown.first

    assert_equal unknown, answer_for(original.id)
    sign_in identities(:carla)
    assert_equal unknown, answer_for(original.id)
    sign_in members(:anna)
    assert_equal unknown, answer_for("00000000-0000-7000-8000-000000000000")
  end

  test "a public file has no private address" do
    photo = ready_photo
    sign_in members(:anna)

    assert_equal 404, answer_for(photo.web_versions.first.file.id).first
    assert_equal 200, answer_for(photo.original.id).first
  end

  test "an SVG or HTML file is downloaded and does not run" do
    sign_in members(:anna)
    {"a.svg" => "<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script></svg>", "a.html" => "<!DOCTYPE html><script>alert(1)</script>", "a.txt" => "a"}.each do |filename, content|
      get private_file_path(keep(filename, content))

      assert_response :success
      assert_equal "application/octet-stream", response.media_type
      assert_match(/\Aattachment; filename="#{filename}"/, response.headers["content-disposition"])
      assert_equal "nosniff", response.headers["x-content-type-options"]
    end
  end

  test "a PDF is shown" do
    sign_in members(:anna)
    get private_file_path(keep("a.pdf", "%PDF-1.4"))

    assert_equal "application/pdf", response.media_type
    assert_match(/\Ainline;/, response.headers["content-disposition"])
  end

  private

  def original = new_photo.original.attachment

  # Any record with a file, whatever it is.
  def keep(filename, content)
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(content), filename:)
    ActiveStorage::Attachment.create!(name: "receipt", record: albums(:castanyada), blob:)
  end

  def answer_for(id)
    get private_file_path(id)
    [response.status, response.body, response.headers.except("x-request-id", "x-runtime", "server-timing", "content-length", "etag")].then { |status, body, headers| [status, headers["cache-control"], body[/<h1>.*?<\/h1>/m]] }
  end
end
