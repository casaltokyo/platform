# A booking that is paid online, and what Stripe tells about it. The fake keeps the payments of Stripe.
module Paying
  STRIPE = Fake::StripeGateway

  private

  def ready_to_pay(...)
    held(...).tap { |booking| assert booking.go_to_pay(seen: booking.total, consent: Consent.read_in([booking.mail_question].compact)), booking.errors.full_messages.to_s }
  end

  def paying(...) = ready_to_pay(...).begin_payment("card").tap(&:start)

  # The person has paid, and only Stripe knows.
  def pay_at_stripe(payment) = STRIPE.pay(payment.reload.stripe_id)

  def stripe_says(type, payment, id: "evt_#{SecureRandom.hex(4)}", **intent)
    event = {id:, type:, created: Time.current.to_i, data: {object: {id: payment.stripe_id, metadata: {payment: payment.id}, **intent}}}
    WebhookEvent.receive source: "stripe", outside_id: id, payload: event.to_json
    carry_out_all
  end

  def stripe_says_of(refund, type, **object)
    id = "evt_#{SecureRandom.hex 4}"
    STRIPE.refunds[refund.id] = StripeGateway::Answer.new(id: refund.stripe_id, status: object[:status], reason: object[:failure_reason])
    WebhookEvent.receive source: "stripe", outside_id: id, payload: {id:, type:, data: {object: {id: refund.stripe_id, metadata: {refund: refund.id}, **object}}}.to_json
    carry_out_all
  end

  # Also what the jobs themselves ask for.
  def carry_out_all
    perform_enqueued_jobs only: CarryOutJob while enqueued_jobs.any? { it["job_class"] == "CarryOutJob" }
  end

  def refuse_card(payment) = stripe_says("payment_intent.payment_failed", payment, last_payment_error: {payment_method: {type: "card"}})

  def asked(call) = STRIPE.sent.select { it[:call] == call }
  def mails = Fake::PostmarkGateway.sent.pluck(:mail)
end
