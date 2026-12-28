# Why Stripe or a bank refuses a payment, in our own words: Stripe has none in Catalan. Whatever is not here gets
# the general one. A card that was lost or that Stripe distrusts gets that one too, because whoever has it must not
# learn why.
module Payment::Refusal
  GENERAL = "general"

  REASONS = {
    "again_later" => %w[approve_with_id issuer_not_available processing_error reenter_transaction try_again_later],
    "amount" => %w[amount_too_large amount_too_small invalid_amount],
    "authentication" => %w[authentication_not_handled authentication_required mobile_device_authentication_required payment_intent_authentication_failure],
    "cvc" => %w[incorrect_cvc invalid_cvc incomplete_cvc],
    "expired" => %w[expired_card],
    "expiry" => %w[incomplete_expiry invalid_expiry_month invalid_expiry_month_past invalid_expiry_year invalid_expiry_year_past],
    "funds" => %w[card_velocity_exceeded insufficient_funds withdrawal_count_limit_exceeded],
    "number" => %w[incomplete_number incorrect_number invalid_number],
    "paypay" => %w[payment_intent_payment_attempt_expired payment_intent_payment_attempt_failed payment_method_customer_decline payment_method_provider_decline payment_method_provider_timeout],
    "repeated" => %w[duplicate_transaction],
    "unsupported" => %w[card_not_supported currency_not_supported invalid_card_type]
  }

  CODES = REASONS.flat_map { |reason, codes| codes.map { [it, reason] } }.to_h
end
