class Fake::CloudflareGateway < CloudflareGateway
  include Fake::Recorder

  def change(path, body, method: "PATCH", token: nil) = record(:change, path:, body:, method:)
end
