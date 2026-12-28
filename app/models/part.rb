# A piece of the platform that the board switches on when it is ready, with the keys it needs.
class Part < ApplicationRecord
  include PubliclyShown
  include InGoogleCalendars

  shown_on_every_page

  KEYS = {
    expenses: [],
    activities: [],
    calendars: %i[google_board_calendar_id google_public_calendar_id google_service_account],
    public_site: %i[cloudflare_api_token cloudflare_zone_id postmark_api_token turnstile_secret_key turnstile_site_key],
    sign_ups: %i[postmark_api_token turnstile_secret_key turnstile_site_key],
    card_payments: %i[stripe_publishable_key stripe_secret_key stripe_webhook_secret],
    paypay: %i[stripe_publishable_key stripe_secret_key stripe_webhook_secret],
    newsletter: %i[postmark_api_token postmark_webhook_password turnstile_secret_key turnstile_site_key],
    inbox: %i[postmark_api_token postmark_webhook_password],
    community_page: [],
    discord: %i[discord_application_id discord_bot_token discord_public_key],
    mail_to_everybody: []
  }

  scope :switched_on, -> { where.not(switched_on_at: nil) }

  validate(if: :switched_on_at) { errors.add :base, I18n.t("gestio.parts.keys_missing", keys: missing_keys.join(", "), locale: :ca) if missing_keys.any? }

  class << self
    def [](name)
      KEYS.fetch name.to_sym
      find_or_initialize_by name:
    end

    def list
      saved = all.index_by(&:name)
      KEYS.keys.map { saved[it.to_s] || new(name: it) }
    end

    def on?(name) = self[name].on?

    def check_keys!
      broken = switched_on.select { it.missing_keys.any? }
      raise "Parts that are on without their keys: #{broken.map { "#{it.name} (#{it.missing_keys.join ", "})" }.join("; ")}" if broken.any?
    end
  end

  # As saved: a part that was refused keeps the new value in memory.
  def on? = switched_on_at_in_database.present?
  def switch_on = on? || update(switched_on_at: Time.current)
  def switch_off = update!(switched_on_at: nil)
  def missing_keys = ServiceKeys.missing(KEYS.fetch(name.to_sym))
  def label = I18n.t(name, scope: "gestio.parts.names", locale: :ca)
  def to_param = name

  # Only where the name does not say what the switch does.
  def explanation = I18n.t(name, scope: "gestio.parts.explanations", locale: :ca, default: nil)

  private

  def purge_from_edge = (name == "public_site") ? EdgePurge.ask_for_everything : super
end
