require "test_helper"
require "support/sample_photos"

class PublicFilesTest < ActionDispatch::IntegrationTest
  include SamplePhotos

  test "Cloudflare keeps a picture for 30 days and browsers for one, with a tag of its own and not that of the pages" do
    photo = ready_photo
    cookies["_other"] = "1"
    get photo.address(:thumbnail)

    assert_response :success
    assert_equal "image/webp", response.media_type
    assert_equal "max-age=86400, public, s-maxage=2592000", response.headers["cache-control"]
    key = photo.web_versions.find(&:thumbnail?).key
    assert_equal ["t-fi-all", "t-#{StoredFile.edge_tag_of key}"], response.headers["cache-tag"].split(",")
    assert_empty response.cookies
    assert_equal File.binread(public_disk.path_for(key)), response.body.b
  end

  test "its address is the same on every host and in both languages" do
    photo = ready_photo
    addresses = %i[ca ja].map { |language| I18n.with_locale(language) { photo.address(:thumbnail) } }
    assert_match %r{\A/fitxers-publics/\w+\.webp\z}, addresses.uniq.sole

    %w[nou.casal.localhost www.casal.localhost].each do |name|
      host! name
      get addresses.first
      assert_response :success
    end
  end

  test "a copy that is still good stays stored" do
    get ready_photo.address(:thumbnail)
    get request.path, headers: {"If-Modified-Since" => response.headers["last-modified"]}

    assert_response :not_modified
    assert_equal "max-age=86400, public, s-maxage=2592000", response.headers["cache-control"]
  end

  test "a deleted picture is gone in every size, a private file is not here, and neither answer is stored" do
    photo = ready_photo
    addresses = %i[thumbnail social].map { photo.address it }
    perform_enqueued_jobs { photo.destroy! }

    [*addresses, "/fitxers-publics/#{new_photo.original.key}"].each do |address|
      get address
      assert_response :not_found
      assert_equal "no-store", response.headers["cache-control"]
    end
  end

  test "a file that is still being written is not there yet" do
    photo = ready_photo
    path = public_disk.path_for(photo.web_versions.find(&:thumbnail?).key)

    [-> { File.truncate path, File.size(path) - 1 }, -> { File.delete path }].each do |change|
      change.call
      get photo.address(:thumbnail)
      assert_response :not_found
    end
  end

  test "an empty file is a file" do
    get keep("a.txt", "").url

    assert_response :success
    assert_empty response.body
  end

  test "while the public site is off a file is shown and not stored" do
    photo = ready_photo
    Part[:public_site].switch_off
    get photo.address(:thumbnail)

    assert_response :success
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "what could run in the browser is a download" do
    get keep("a.svg", "<svg xmlns='http://www.w3.org/2000/svg'><script>alert(1)</script></svg>").url

    assert_equal ["application/octet-stream", "nosniff"], [response.media_type, response.headers["x-content-type-options"]]
    assert_match(/\Aattachment; filename="a.svg"/, response.headers["content-disposition"])
  end

  test "a part of a video is sent as such" do
    get keep("a.mp4", "0123456789").url, headers: {"Range" => "bytes=2-4"}

    assert_response :partial_content
    assert_equal ["234", "bytes 2-4/10", "video/mp4"], [response.body, response.headers["content-range"], response.media_type]
  end

  private

  def keep(filename, content) = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(content), filename:, service_name: StoredFile::PUBLIC)
end
