require "test_helper"

class GoogleDriveGatewayTest < ActiveSupport::TestCase
  FILES = "https://www.googleapis.com/drive/v3/files"
  ANY_FILE = /#{Regexp.escape FILES}/
  KEY = OpenSSL::PKey::RSA.new(2048)
  ACCOUNT = {client_email: "platform@example.com", private_key: KEY.to_pem}.to_json

  setup do
    @token = stub_request(:post, "https://oauth2.googleapis.com/token").to_return body: {access_token: "token"}.to_json
  end

  test "it signs in as the service account, once" do
    stub_request(:get, ANY_FILE).to_return body: {files: []}.to_json

    drive { it.list(folder: "f") && it.list(folder: "g") }

    assert_requested @token, times: 1
    assert_requested(:post, "https://oauth2.googleapis.com/token") do |request|
      head, claims, signature = URI.decode_www_form(request.body).to_h.fetch("assertion").split(".")
      claimed = JSON.parse(Base64.urlsafe_decode64(claims))
      assert KEY.public_key.verify("SHA256", Base64.urlsafe_decode64(signature), "#{head}.#{claims}")
      assert_equal ["platform@example.com", "https://www.googleapis.com/auth/drive"], claimed.values_at("iss", "scope")
      assert_equal 3600, claimed["exp"] - claimed["iat"]
    end
  end

  test "a folder is read to its last page, in shared drives too" do
    query = {"q" => "'f' in parents and trashed = false", "supportsAllDrives" => "true", "includeItemsFromAllDrives" => "true"}
    stub_request(:get, FILES).with(query: hash_including(query), headers: {"Authorization" => "Bearer token"})
      .to_return(body: {files: [file("1", "Fotos", GoogleDriveGateway::FOLDER)], nextPageToken: "p"}.to_json)
    second = stub_request(:get, FILES).with(query: hash_including(query.merge("pageToken" => "p")))
      .to_return(body: {files: [file("2", "a.pdf", "application/pdf")]}.to_json)

    entries = drive { it.list folder: "f" }

    assert_equal [["1", "Fotos", true], ["2", "a.pdf", false]], entries.map { [it.id, it.name, it.folder?] }
    assert_requested second
  end

  test "a folder is created inside another" do
    request = stub_request(:post, FILES).with(query: hash_including("supportsAllDrives" => "true"),
      body: {name: "Fotos", mimeType: GoogleDriveGateway::FOLDER, parents: ["f"], appProperties: {casal: "m"}}).to_return(body: file("1", "Fotos", GoogleDriveGateway::FOLDER).to_json)

    assert_equal "1", drive { it.create_folder name: "Fotos", parent: "f", mark: "m" }.id
    assert_requested request
  end

  test "what was made with a mark is found by it, in its folder" do
    query = "'f' in parents and appProperties has { key='casal' and value='m' } and trashed = false"
    stub_request(:get, FILES).with(query: hash_including("q" => query, "includeItemsFromAllDrives" => "true")).to_return({body: {files: [file("1", "Fotos", GoogleDriveGateway::FOLDER)]}.to_json}, {body: {files: []}.to_json})

    assert_equal ["1", nil], drive { |gateway| Array.new(2) { gateway.find(mark: "m", folder: "f")&.id } }
  end

  test "a folder gets another name, and a file goes to the bin, unless Drive does not find it" do
    renamed = stub_request(:patch, "#{FILES}/1").with(query: hash_including("supportsAllDrives" => "true"), body: {name: "Nou"}).to_return(body: file("1", "Nou", GoogleDriveGateway::FOLDER).to_json)
    removed = stub_request(:patch, "#{FILES}/2").with(query: hash_including({}), body: {trashed: true}).to_return({body: file("2", "a", "image/jpeg").to_json}, {status: 404, body: {error: {code: 404}}.to_json})

    drive do |gateway|
      gateway.rename "1", "Nou"
      gateway.remove "2"
      assert_raises(GoogleDriveGateway::NotThere) { gateway.remove "2" }
    end
    assert_requested renamed
    assert_requested removed, times: 2
  end

  test "a file is read, and a Google document as another type" do
    stub_request(:get, "#{FILES}/1").with(query: hash_including("alt" => "media")).to_return(body: "bytes")
    stub_request(:get, "#{FILES}/2/export").with(query: hash_including("mimeType" => "text/markdown")).to_return(body: "# Guió".b)

    assert_equal ["bytes", "# Guió"], drive { [it.read("1"), it.read("2", as: "text/markdown")] }
  end

  test "work that lasts more than an hour asks for another token" do
    stub_request(:get, "#{FILES}/1").with(query: hash_including("alt" => "media")).to_return(body: "bytes")
    drive { |gateway| 2.times { gateway.read("1").then { gateway.read("1") }.then { travel 1.hour } } }

    assert_requested :post, "https://oauth2.googleapis.com/token", times: 2
  end

  test "after a failed sign in, the next call signs in again" do
    stub_request(:post, "https://oauth2.googleapis.com/token").to_return({status: 503}, {body: {access_token: "token"}.to_json})
    stub_request(:get, "#{FILES}/1").with(query: hash_including("alt" => "media"), headers: {"Authorization" => "Bearer token"}).to_return(body: "bytes")

    drive do |gateway|
      assert_raises(ApplicationGateway::Unavailable) { gateway.read "1" }
      assert_equal "bytes", gateway.read("1")
    end
  end

  test "a file is uploaded in the session that Drive opens" do
    session = "https://www.googleapis.com/upload/session"
    start = stub_request(:post, "https://www.googleapis.com/upload/drive/v3/files").with(query: hash_including("uploadType" => "resumable"),
      body: {name: "a.png", parents: ["f"], appProperties: {casal: "m"}}, headers: {"X-Upload-Content-Type" => "image/png"}).to_return(headers: {"Location" => session})
    content = file_fixture("picture.png")
    received = stub_request(:put, session).with(headers: {"Content-Length" => content.size.to_s}, body: content.binread)
      .to_return(body: file("1", "a.png", "image/png").to_json)

    assert_equal "1", drive { |gateway| content.open("rb") { it.read && gateway.upload(it, name: "a.png", content_type: "image/png", folder: "f", mark: "m") } }.id
    assert_requested start
    assert_requested received
  end

  test "an upload of which only a part arrived can be tried again" do
    session = "https://www.googleapis.com/upload/session"
    stub_request(:post, /upload/).to_return headers: {"Location" => session}
    stub_request(:put, session).to_return status: 308

    assert_raises(ApplicationGateway::Unavailable) { drive { it.upload StringIO.new("bytes"), name: "a", content_type: "text/plain", folder: "f", mark: "m" } }
  end

  test "a rate limit may pass, and another 403 will not" do
    {"userRateLimitExceeded" => ApplicationGateway::Unavailable, "insufficientFilePermissions" => ApplicationGateway::Refused}.each do |reason, expected|
      stub_request(:get, ANY_FILE).to_return status: 403, body: {error: {code: 403, message: "File not found: fitxa-anna", errors: [{reason:}]}}.to_json
      error = assert_raises(expected) { drive { it.read "1" } }
      assert_equal "www.googleapis.com: 403 #{reason}", error.message
    end
  end

  test "an answer that says no reason is still told apart by its status" do
    ["<html>", "[]", "null", {error: {errors: [{domain: "global"}]}}.to_json].each do |body|
      {403 => ApplicationGateway::Refused, 503 => ApplicationGateway::Unavailable}.each do |status, expected|
        stub_request(:get, ANY_FILE).to_return(status:, body:)
        assert_match(/\Awww.googleapis.com: #{status}/, assert_raises(expected) { drive { it.list folder: "f" } }.message)
      end
    end
  end

  test "a key that Google does not accept is refused with Google's reason" do
    stub_request(:post, "https://oauth2.googleapis.com/token").to_return status: 400, body: {error: "invalid_grant", error_description: "Invalid JWT Signature."}.to_json

    error = assert_raises(ApplicationGateway::Refused) { drive { it.read "1" } }
    assert_includes error.message, "Invalid JWT Signature."
  end

  test "the fake keeps folders and files" do
    fake = GoogleDriveGateway.current(part: nil)
    folder = fake.create_folder(name: "Fotos", parent: "root", mark: "m")
    file = fake.upload(StringIO.new("bytes").tap(&:read), name: "a.png", content_type: "image/png", folder: folder.id, mark: "n")

    assert_equal [folder], GoogleDriveGateway.current(part: nil).list(folder: "root")
    assert_equal [file], fake.list(folder: folder.id)
    assert_equal "bytes", fake.read(file.id)
    assert_raises(ApplicationGateway::Refused) { fake.read "unknown" }
  end

  private

  def drive(&) = on_the_server(google_service_account: ACCOUNT, google_activities_folder_id: "f") { yield GoogleDriveGateway.current(part: nil) }

  def file(id, name, type) = {id:, name:, mimeType: type}
end
