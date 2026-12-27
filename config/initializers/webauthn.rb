WebAuthn.configure do |config|
  config.rp_name = "Casal Català Tokyo"
  # The name a passkey belongs to, shared by every address of the platform: a passkey made on one
  # works on the others, also after the site moves.
  config.rp_id = Rails.configuration.x.passkeys.domain
  config.allowed_origins = Rails.configuration.x.passkeys.origins
  # Not from inside a page of somebody else.
  config.verify_cross_origin = true
end
