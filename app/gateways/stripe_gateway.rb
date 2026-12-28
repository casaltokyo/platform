# Stripe takes the money that is paid online. It gets the amount and the identifier of our row, and nothing about
# who comes to an activity.
#
# Every request that moves money carries a key made of the row, so that the same request sent again gets the first
# answer. Stripe may forget a key after a day, so a refund is looked for before it is made.
class StripeGateway < ApplicationGateway
  self.keys = %i[stripe_publishable_key stripe_secret_key stripe_webhook_secret]

  # Stripe said that what we ask is not possible, so nothing was made or changed. code is its reason.
  Rejected = Class.new(Refused) { attr_accessor :code }

  LIVE = /\A[a-z]+_live_/
  # Closed already, or in the middle of a payment.
  NOT_CANCELLED = "payment_intent_unexpected_state"

  # status is Stripe's: "succeeded", "canceled", or one of those in between.
  Intent = Data.define(:id, :status, :client_secret, :received_at)
  Details = Data.define(:way, :fee)
  Answer = Data.define(:id, :status, :reason)
  # A line of Stripe's own list: a payment, a refund, or something other. about is the identifier that our row has.
  # What goes out is negative, and undone says that the refund failed afterwards.
  Movement = Data.define(:id, :kind, :about, :amount, :fee, :at, :undone)

  # A card, and the ways of one country, such as PayPay.
  PAYMENTS = %w[charge payment]
  # Between the account at Stripe and the one at the bank. The Casal wins and loses nothing with it.
  TO_THE_BANK = /\Apayout/

  class << self
    # No money moves with test keys, nor with the stand-in.
    def test? = !Rails.configuration.x.live_services || !live?(:stripe_secret_key)

    # Why the keys that are there must not be used, or nil. The first address of the site is where the platform is
    # tried. open says whether anybody can come.
    def wrong_keys(open:)
      return unless Rails.configuration.x.live_services && ServiceKeys.missing(keys).empty?
      return :mixed_keys unless live?(:stripe_secret_key) == live?(:stripe_publishable_key)

      if test? then :test_keys_when_open if open
      elsif Rails.configuration.x.site_hosts.one? then :live_keys_on_test_address
      end
    end

    # Where people pay: real money never at the address for trying, and invented money only there. Nil where every
    # address will do.
    def host
      return unless Rails.configuration.x.live_services

      test? ? Rails.configuration.x.site_hosts.first : Rails.configuration.x.site_hosts.second
    end

    private

    def live?(name) = ServiceKeys[name].match?(LIVE)
  end

  # Sent again for the same payment, it gives the same one.
  def start(payment)
    intent_from call { it.payment_intents.create({amount: payment.amount, currency: "jpy", allowed_payment_method_types: payment.accepts, metadata: {payment: payment.id}}, {idempotency_key: "payment/#{payment.id}"}) }
  end

  # Afterwards the payment is canceled, or it is as the answer says.
  def cancel(id)
    intent_from call { it.payment_intents.cancel(id) }
  rescue Rejected => error
    raise unless error.code == NOT_CANCELLED

    intent_from call { it.payment_intents.retrieve(id, {expand: %w[latest_charge]}) }
  end

  # How it was paid and what Stripe keeps. The fee is nil until Stripe has counted it.
  def details(id)
    charge = call { it.payment_intents.retrieve(id, {expand: %w[latest_charge.balance_transaction]}) }.latest_charge
    method = charge.payment_method_details
    Details.new(way: ((method.type == "card") ? wallet_of(method.card) : method.type), fee: charge.balance_transaction&.fee)
  end

  def refund(refund)
    id = refund.payment.stripe_id
    answer = call { it.refunds.list({payment_intent: id, limit: 100}) }.data.find { it.metadata["refund"] == refund.id }
    answer ||= call { it.refunds.create({payment_intent: id, amount: refund.amount, metadata: {refund: refund.id}}, {idempotency_key: "refund/#{refund.id}"}) }
    Answer.new(id: answer.id, status: answer.status, reason: answer.try(:failure_reason) || answer.try(:pending_reason))
  end

  # Whether Stripe has the money of a refund that it does not make. Somebody can have given it back in Stripe's own pages,
  # or the bank of the person can have claimed it.
  def holds_money_of?(refund)
    charge = call { it.payment_intents.retrieve(refund.payment.stripe_id, {expand: %w[latest_charge]}) }.latest_charge
    !charge.disputed && charge.amount - charge.amount_refunded >= refund.amount
  end

  # Yen that can go back now.
  def available = call { it.balance.retrieve }.available.select { it.currency == "jpy" }.sum(&:amount)

  # What happened between two moments, the newest first. Stripe gives a hundred at a time.
  def movements(from, to)
    call do |stripe|
      stripe.balance_transactions.list({created: {gte: from.to_i, lte: to.to_i}, limit: 100, expand: %w[data.source]}).auto_paging_each.reject { it.type.match? TO_THE_BANK }.map { movement_from it }
    end
  end

  # For trying: what the browser of a person does, with the test card of Stripe.
  def pay_with_test_card(id)
    raise "Only with the test keys." unless self.class.test?

    call { it.payment_intents.confirm(id, {payment_method: "pm_card_visa", return_url: "https://example.com"}) }
  end

  # Without it Apple Pay and Google Pay do not show at that address. Says whether it was new.
  def register(host)
    return false if call { it.payment_method_domains.list({domain_name: host, enabled: true}) }.data.any?

    call { it.payment_method_domains.create({domain_name: host}) }
    true
  end

  private

  def wallet_of(card) = Payment::WALLETS.find { it == card.try(:wallet)&.type } || "card"

  def movement_from(line)
    source = line.source
    kind, about, undone = case source.try(:object)
    when "charge" then [:payment, source.payment_intent || source.id] if line.type.in? PAYMENTS
    when "refund" then [:refund, source.id, source.status.in?(Refund::FAILED)]
    end
    Movement.new(id: line.id, kind: kind || :other, about:, amount: line.amount, fee: line.fee, at: Time.zone.at(line.created), undone: !!undone)
  end

  def intent_from(intent)
    charge = intent.try(:latest_charge)
    Intent.new(id: intent.id, status: intent.status, client_secret: intent.try(:client_secret), received_at: (Time.zone.at(charge.created) if charge.respond_to?(:created)))
  end

  def call
    yield Stripe::StripeClient.new(ServiceKeys[:stripe_secret_key]).v1
  rescue Stripe::APIConnectionError, *NETWORK_ERRORS => error
    raise Unavailable, "Stripe: #{error.class.name.demodulize}"
  rescue Stripe::StripeError => error
    raise failure_of(error)
  end

  # Stripe's own message can quote what was sent, so only its code goes on.
  def failure_of(error)
    message = ["Stripe:", error.class.name.demodulize, error.http_status, error.code].compact.join(" ")
    return Unavailable.new(message) if later?(error)

    error.is_a?(Stripe::InvalidRequestError) ? Rejected.new(message).tap { it.code = error.code } : Refused.new(message)
  end

  # 409 is another request with the same key that is still on its way.
  def later?(error) = error.http_status.nil? || error.http_status >= 500 || error.http_status.in?([409, 429])
end
