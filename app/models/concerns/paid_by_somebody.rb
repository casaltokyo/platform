# What payments are for: something Payable, or what was sold in the site before this one.
module PaidBySomebody
  extend ActiveSupport::Concern

  included do
    has_many :payments, as: :payable, dependent: :restrict_with_exception

    # Without money that still has to go back.
    scope :settled, -> { where.not(id: Payment.where(payable_type: klass.polymorphic_name, id: Refund.unsettled.select(:payment_id)).select(:payable_id)) }
  end

  # Who the row or its contact says that paid, while one of them does.
  def payer_details = {name: try(:name) || contact&.name, email_address: try(:email_address) || contact&.email_address}

  # Whether money has to go back that is no refund yet.
  def owed_after_cancelling? = false

  private

  # The accounts have to say who paid for as long as they are kept, also when nothing else knows the person any more.
  def remember_payer
    details = payer_details
    payments.each { it.remember_payer(**details) } if details.values.any?
  end
end
