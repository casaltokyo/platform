class Fake::CloudflareGateway < CloudflareGateway
  include Fake::Recorder

  def change(path, body, method: "PATCH") = record(:change, path:, body:, method:)
end
