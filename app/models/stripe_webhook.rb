# What Stripe tells about a payment. The payment carries the identifier of our row. One without it was made by
# hand in Stripe's own pages.
module StripeWebhook
  # Begins the identifiers of what bin/rails payments:try asks for, which has no row.
  TRIAL = "trial-"

  def self.process(event)
    intent = event.data.dig("data", "object")
    id = intent.dig("metadata", "payment")
    return if id.nil? || id.start_with?(TRIAL)

    case event.data["type"]
    when "payment_intent.succeeded"
      Payment.find(id).succeed(received_at: Time.zone.at(event.data["created"]), stripe_id: intent["id"])
    when "payment_intent.payment_failed"
      Payment.find(id).refuse_card if intent.dig("last_payment_error", "payment_method", "type") == "card"
    end
  end
end
