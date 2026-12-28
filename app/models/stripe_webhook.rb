# What Stripe tells about a payment or a refund. Each carries the identifier of our row. One without it was made by hand
# in Stripe's own pages.
module StripeWebhook
  # Begins the identifiers of what bin/rails payments:try asks for, which has no row.
  TRIAL = "trial-"

  def self.process(event)
    told = event.data.dig("data", "object")
    if event.data["type"].start_with?("refund.") then about_refund(told)
    else about_payment(event, told)
    end
  end

  def self.about_refund(told)
    id = told.dig("metadata", "refund")
    Refund.find(id).heard_from_stripe(told["status"], told["failure_reason"]) unless id.nil? || id.start_with?(TRIAL)
  end

  def self.about_payment(event, intent)
    id = intent.dig("metadata", "payment")
    return if id.nil? || id.start_with?(TRIAL)

    case event.data["type"]
    when "payment_intent.succeeded"
      Payment.find(id).succeed(received_at: Time.zone.at(event.data["created"]), stripe_id: intent["id"])
    when "payment_intent.payment_failed"
      Payment.find(id).refuse_card if intent.dig("last_payment_error", "payment_method", "type") == "card"
    end
  end

  private_class_method :about_refund, :about_payment
end
