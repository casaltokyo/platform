# A mail about a pack of lessons. It is a row, so that it is not lost when its worker is killed.
class LessonPack::Message < ApplicationRecord
  include Claimable
  include Sensitive

  belongs_to :lesson_pack, inverse_of: :messages
  belongs_to :payment, optional: true
  belongs_to :refund, optional: true

  enum :kind, %w[offer confirmation payment_returned refunded refund_by_hand stopped].index_by(&:itself), validate: true

  # What it says can be over before it leaves.
  def current?
    case kind
    when "offer" then lesson_pack.open_to_pay?
    when "confirmation" then lesson_pack.paid?
    when "payment_returned", "stopped" then true
    when "refunded" then refund.refunded_at.present?
    when "refund_by_hand" then refund.by_hand? && refund.refunded_at.nil?
    end
  end

  private

  def work
    LessonPackMailer.with(lesson_pack:, payment:, refund:).public_send(kind).deliver_now if current?
  end
end
