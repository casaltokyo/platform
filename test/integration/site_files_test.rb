require "test_helper"
require "support/sample_photos"

class SiteFilesTest < ActionDispatch::IntegrationTest
  include SamplePhotos

  setup { sign_in members(:anna) }

  test "a file that is sent answers with its place in the list, or with the reason why not" do
    post gestio_site_files_path(wanted: "documents"), params: {file: sent(".pdf", "%PDF-1.4 prova", "Bases & premis.pdf")}
    assert_response :success
    assert_equal "<option value=\"#{SiteFile.latest.first.id}\">Bases &amp; premis.pdf</option>", response.body

    assert_no_difference -> { SiteFile.count } do
      post gestio_site_files_path(wanted: "videos"), params: {file: sent(".pdf", "%PDF-1.4 prova", "Bases.pdf")}
      assert_response :unprocessable_content
      post gestio_site_files_path(wanted: "documents"), params: {file: sent(".exe", "MZ", "joc.exe")}
    end
    assert_response :unprocessable_content
    assert_equal "text/plain", response.media_type
    assert_match(/no es pot fer servir/, response.body)
  end

  test "the list shows the files and deletes one, and the page that had it goes on without it" do
    get gestio_site_files_path
    assert_equal %w[castell.mp4 programa.pdf], css_select("main li a").map(&:text).sort
    delete gestio_site_file_path(site_files(:programme))
    follow_redirect!
    assert_select "[role=status]", "«programa.pdf» s'ha esborrat."

    get "/qui-som"
    assert_response :success
    assert_select "article video"
    assert_select "article p", {text: /programa/, count: 0}
  end

  private

  def sent(ending, content, name) = Rack::Test::UploadedFile.new(with_ending(ending, content), original_filename: name)
end
