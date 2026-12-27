# A piece of the platform that the board switches on when it is ready, with the keys it needs.
class Part < ApplicationRecord
  KEYS = {
    expenses: %i[openrouter_api_key],
    activities: %i[google_service_account],
    public_site: %i[postmark_api_token],
    sign_ups: %i[postmark_api_token],
    card_payments: %i[stripe_publishable_key stripe_secret_key stripe_webhook_secret],
    paypay: %i[stripe_publishable_key stripe_secret_key stripe_webhook_secret],
    newsletter: %i[postmark_api_token postmark_webhook_password],
    inbox: %i[postmark_api_token postmark_webhook_password],
    community_page: [],
    discord: %i[discord_application_id discord_bot_token discord_public_key]
  }

  scope :switched_on, -> { where.not(switched_on_at: nil) }

  validate(if: :on?) { errors.add :base, I18n.t("gestio.parts.keys_missing", keys: missing_keys.join(", "), locale: :ca) if missing_keys.any? }

  class << self
    def [](name)
      raise KeyError, "There is no part called #{name}" unless KEYS.key? name.to_sym
      find_or_initialize_by name:
    end

    def list = KEYS.keys.map { self[it] }
    def on?(name) = self[name].on?

    # Called when the server starts. A part that is on without its key would fail at every use.
    def check_keys!
      broken = switched_on.select { it.missing_keys.any? }
      raise "Parts that are on without their keys: #{broken.map { "#{it.name} (#{it.missing_keys.join ", "})" }.join("; ")}" if broken.any?
    end
  end

  def on? = switched_on_at.present?
  def switch_on = on? || update(switched_on_at: Time.current)
  def switch_off = update!(switched_on_at: nil)
  def missing_keys = ServiceKeys.missing(KEYS.fetch(name.to_sym))
  def label = I18n.t(name, scope: "gestio.parts.names", locale: :ca)
  def to_param = name
end
