# What Stripe keeps of a payment. Stripe counts it after the money has come, so a job asks for it. amount is nil
# until then.
class Payment::Fee < ApplicationRecord
  include Claimable
  include Sensitive

  belongs_to :payment, inverse_of: :fee

  private

  def work
    details = StripeGateway.current(part: nil).details(payment.stripe_id)
    # The browser said which button was pressed, and Stripe knows how it was paid.
    payment.update! way: details.way
    raise ApplicationGateway::Unavailable.because(:fee_not_counted) unless details.fee

    update! amount: details.fee
  end
end
