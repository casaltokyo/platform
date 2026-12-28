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
    classes: %i[postmark_api_token turnstile_secret_key turnstile_site_key],
    card_payments: %i[stripe_publishable_key stripe_secret_key stripe_webhook_secret],
    paypay: %i[stripe_publishable_key stripe_secret_key stripe_webhook_secret],
    newsletter: %i[postmark_api_token postmark_webhook_password turnstile_secret_key turnstile_site_key],
    inbox: %i[postmark_api_token postmark_webhook_password],
    community_page: [],
    photo_uploads: %i[turnstile_secret_key turnstile_site_key],
    discord: %i[discord_application_id discord_bot_token discord_channel_id discord_public_key],
    mail_to_everybody: []
  }
  PAID_ONLINE = Payment::KINDS.values.map { it[:part].to_s }
  # With both on, anybody can come.
  OPEN_THE_SITE = %w[public_site mail_to_everybody]

  scope :switched_on, -> { where.not(switched_on_at: nil) }

  validate(if: :switched_on_at) { errors.add :base, I18n.t("gestio.parts.keys_missing", keys: missing_keys.join(", "), locale: :ca) if missing_keys.any? }
  validate(if: :switched_on_at) { errors.add :base, I18n.t(wrong_keys, scope: "gestio.parts", locale: :ca) if wrong_keys }

  # Until now nobody was offered a place that could not be paid.
  after_save -> { Booking.offer_what_is_free }, if: -> { switched_on_at && name.in?(PAID_ONLINE) }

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

    def open_to_everybody? = switched_on.where(name: OPEN_THE_SITE).count == OPEN_THE_SITE.size

    # Whoever writes in a form is trying the site while it has only the address for that. What they send gets the
    # test mark, and is deleted before the site opens. Once it has the address of visitors a part can be switched off
    # for some hours, and what people send then is real.
    def trying? = !open_to_everybody? && !Rails.configuration.x.site_hosts.many?

    def without_keys = switched_on.select { it.missing_keys.any? }

    def check_keys!
      broken = without_keys
      wrong = switched_on.filter_map(&:wrong_keys).uniq
      raise "The keys of Stripe cannot be used here: #{wrong.join ", "}" if wrong.any?
      raise "Parts that are on without their keys: #{broken.map { "#{it.name} (#{it.missing_keys.join ", "})" }.join("; ")}" if broken.any?
    end
  end

  # As saved: a part that was refused keeps the new value in memory.
  def on? = switched_on_at_in_database.present?
  def switch_on = on? || update(switched_on_at: Time.current)
  def switch_off = update!(switched_on_at: nil)
  def missing_keys = ServiceKeys.missing(KEYS.fetch(name.to_sym))

  # Invented money where the site is open, or real money where it is tried.
  def wrong_keys
    others = Part.switched_on.where.not(name:).pluck(:name)
    return unless [*others, name].intersect?(PAID_ONLINE) && name.in?(PAID_ONLINE + OPEN_THE_SITE)

    StripeGateway.wrong_keys(open: (OPEN_THE_SITE - [*others, name]).none?)
  end

  def label = I18n.t(name, scope: "gestio.parts.names", locale: :ca)
  def to_param = name

  # Only where the name does not say what the switch does.
  def explanation = I18n.t(name, scope: "gestio.parts.explanations", locale: :ca, default: nil)

  private

  def purge_from_edge = (name == "public_site") ? EdgePurge.ask_for_everything : super
end
