# Somebody who gave up a place after the date to get everything back, and asks for the money. A member answers, and the
# person reads that answer. moved says that the Casal had changed the day, the hour or the place since they signed up:
# then they get all of it.
class RefundRequest < ApplicationRecord
  include Sensitive

  belongs_to :booking, inverse_of: :refund_requests
  belongs_to :payment
  belongs_to :answered_by, class_name: "Member", optional: true
  has_many :board_notices, as: :subject, dependent: :delete_all
  has_many :messages, class_name: "Booking::Message", dependent: :destroy

  encrypts :reason, :answer

  enum :state, %w[waiting granted refused].index_by(&:itself), default: "waiting"

  normalizes :reason, :answer, with: -> { it.gsub("\r\n", "\n").strip.presence }

  validates :amount, numericality: {only_integer: true, greater_than: 0}
  validates :reason, :answer, length: {maximum: Refund::LONGEST_NOTE}

  after_create { board_notices.create! kind: "refund_request" }

  # All that can still go back: a member can have given back a part for another reason.
  def to_give = [amount, payment.can_go_back].min

  def owed_whole? = moved? && !booking.perhaps_given_back?(payment)

  # Whoever has a right to all of it can only hear no when a member noted money by hand that had never come.
  def can_be_turned_down? = !owed_whole? || payment.by_hand?

  # Each is false when another member answered first, or when something is missing.
  def grant_all(by:)
    answer_with(state: "granted", by:) { to_give.zero? || give_back(to_give, by:) }
  end

  def grant_part(part, by:, answer:)
    answer_with(state: "granted", by:, answer:) do
      next refuse(:moved_gets_all) if owed_whole?
      next refuse(:part) unless part.between?(1, amount - 1) && part <= to_give
      next refuse(:no_answer) unless self.answer

      give_back part, by:
    end
  end

  def turn_down(by:, answer:)
    answer_with(state: "refused", by:, answer:) do
      next refuse(:moved_gets_all) unless can_be_turned_down?
      next refuse(:no_answer) unless self.answer

      booking.messages.create! kind: "refund_refused", refund_request: self
    end
  end

  private

  def answer_with(state:, by:, answer: nil)
    with_lock do
      errors.clear
      done = waiting? ? update(state:, answer:, answered_by: by, answered_at: Time.current) && yield : refuse(:answered_already)
      done || raise(ActiveRecord::Rollback)
    end.present?
  end

  def give_back(amount, by:) = payment.return_money("requested", amount:, note: answer, by:)

  def refuse(reason)
    errors.add :base, reason, message: Refund.refusal(reason)
    false
  end
end
