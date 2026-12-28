# A mail about a donation. It is a row, so that it is not lost when its worker is killed.
class Donation::Message < ApplicationRecord
  include Claimable
  include Sensitive

  belongs_to :donation, inverse_of: :messages
  belongs_to :refund, optional: true

  enum :kind, %w[thanks refunded refund_by_hand].index_by(&:itself), validate: true

  # A member can have changed how a refund goes back since it was written.
  def current?
    case kind
    when "thanks" then true
    when "refunded" then refund.refunded_at.present?
    when "refund_by_hand" then refund.by_hand? && refund.refunded_at.nil?
    end
  end

  private

  def work
    DonationMailer.with(donation:, refund:).public_send(kind).deliver_now if current?
  end
end
