# Money of a payment that goes back. Stripe gives back what it took: it is asked whether it has made this refund before
# it is asked for it, however late the next try is. What came by hand, or what Stripe can no longer give back, waits
# for a member among the reimbursements, and what was charged with Square is a task.
class Refund < ApplicationRecord
  include Claimable
  include HasTasks
  include Importable
  include Reimbursable
  include Sensitive

  # What was paid for something that nobody got.
  NOT_ACCEPTED = %w[places_full not_expected]
  BY_MEMBER = %w[faulty double mistake other]
  LONGEST_NOTE = 1000
  FAILED = %w[failed canceled]
  # Stripe has no money of ours to give back now. It can have some later.
  NO_MONEY = %w[balance_insufficient insufficient_funds]
  # Somebody stopped it in Stripe's own pages, or the bank of the person has claimed it.
  NO_OTHER_WAY = %w[charge_for_pending_refund_disputed merchant_request]

  # Only members read these.
  def self.refusal(reason) = ->(*) { I18n.t(reason, scope: "gestio.refunds.refusals", locale: :ca) }

  # Without one when the payment was of an earlier year and is gone. See outlive_payment.
  belongs_to :payment, inverse_of: :refunds, optional: true
  belongs_to :decided_by, class_name: "Member", optional: true

  has_many :booking_messages, class_name: "Booking::Message", dependent: :destroy
  has_many :donation_messages, class_name: "Donation::Message", dependent: :destroy
  has_many :lesson_pack_messages, class_name: "LessonPack::Message", dependent: :destroy

  encrypts :note, :person, :email_address

  validates :payment, presence: true, on: :create

  enum :reason, [*NOT_ACCEPTED, "cancelled", "requested", "activity_cancelled", "lessons_not_given", "old_site", *BY_MEMBER].index_by(&:itself), prefix: :because

  normalizes :note, with: -> { it.gsub("\r\n", "\n").strip.presence }

  validates :amount, numericality: {only_integer: true, greater_than: 0}
  validates :reason, presence: true
  # It is deleted with the person, and the refund goes on.
  validates :note, presence: true, on: :create, if: -> { reason.in? BY_MEMBER }
  validates :note, length: {maximum: LONGEST_NOTE}
  validate -> { errors.add :amount, :less_than_or_equal_to, count: payment.left if amount.to_i > payment.left }, on: :create

  validate -> { errors.add :base, :nobody_to_pay, message: self.class.refusal(:nobody_to_pay) if by_hand? && owed_to.nil? }, on: :create

  before_validation -> { assign_attributes by_hand: payment.goes_back_by_hand?, state: "done" }, on: :create, if: -> { !given_back? && (payment.by_hand? || payment.at_square?) }
  after_create_commit :carry_out_later, if: :pending?
  after_update_commit -> { carry_out_later }, if: -> { pending? && saved_change_to_due_at? && !due_at.future? }
  after_create -> { payment.payable.refund_by_hand self }, if: :by_hand?
  after_create :ask_for_square, if: :at_square?

  scope :unsettled, -> { where(refunded_at: nil) }
  # For a "not in" of payments: one NULL among them, and it finds nothing.
  scope :with_payment, -> { where.not(payment_id: nil) }

  def self.forget_old = where(payment: nil, refunded_at: ...CasalYear.kept_from.beginning_of_day).find_each.count(&:destroy!)

  # Who gets it, for the board.
  def payer = payment ? payment.payer : [person, email_address].compact.join(" · ").presence

  def outlive_payment
    known = payment.payable.payer_details
    update_columns person: payment.person || known[:name], email_address: payment.email_address || known[:email_address], payment_id: nil
  end

  def owed = by_hand? ? amount : 0
  def owed_to = payment.payable.contact

  def given_back? = refunded_at.present?
  def to_give_by_hand? = by_hand? && !given_back?

  # A member sent it, or took that back.
  def money_sent(on:)
    update! refunded_at: on
    payment.payable.refunded self
  end

  # Undone among the reimbursements: it is not sent after all.
  def wait_again
    self.refunded_at = nil
    super
  end

  # What Stripe tells later, and then it is asked how the refund is. It can fail weeks after Stripe said that it was
  # done, and succeed after we gave up asking.
  def heard_from_stripe(status)
    with_lock do
      undone = status.in?(FAILED) && done? && !by_hand?
      # Its work is writing down an older answer at this moment. The news comes again in a minute.
      raise ApplicationGateway::Unavailable.because(:refund_waiting, reason: status) if status.in?(FAILED) && in_progress?

      # A member sent it another way, or is about to, after Stripe had not answered.
      Incident.leave ApplicationGateway::Refused.because(:refund_twice), key: incident_key, kind: incident_kind, record: self if by_hand? && status == "succeeded"
      update! state: "pending", attempts: 0, due_at: Time.current, refunded_at: nil if pending? || undone || (failed? && status == "succeeded")
    end
  end

  # Only a member can do it, in Square's own pages.
  def at_square? = !!payment&.at_square? && !by_hand? && refunded_at.nil?

  def task_done(_task)
    money_sent on: Time.current if at_square?
  end

  def task_taken_back(_task) = !by_hand? && update!(refunded_at: nil)

  # For a member who has looked at Stripe or Square and knows that the person did not get the money.
  def another_way? = (failed? || at_square?) && !!owed_to

  def pay_another_way(by:)
    with_lock do
      next false unless another_way?

      Incident.solve key: incident_key
      go_by_hand
      tasks.undone.each { it.finish by: }
      true
    end
  end

  private

  def ask_for_square
    Task.ask I18n.t("gestio.refunds.square_task", amount: amount.to_fs(:delimited, delimiter: "."), locale: :ca),
      kind: "square_refund", about: self, due_on: 3.days.from_now.to_date
  end

  def work_and_finish
    answer = StripeGateway.current(part: nil).refund(self)
    update! stripe_id: answer.id
    case answer.status
    when "succeeded" then finish_and_tell
    when "pending", "requires_action" then wait_for answer.reason
    else end_another_way answer.reason
    end
  rescue StripeGateway::Rejected => error
    NO_MONEY.include?(error.code) ? wait_for(error.code) : end_another_way(error.code)
  end

  def finish_and_tell
    transaction do
      finish! refunded_at: Time.current
      payment.payable.refunded self
    end
  end

  def end_another_way(reason)
    another_way = owed_to && NO_OTHER_WAY.exclude?(reason) && StripeGateway.current(part: nil).holds_money_of?(self)
    raise ApplicationGateway::Refused.because(:refund_failed, reason:) unless another_way

    transaction do
      finish!
      go_by_hand
    end
  end

  def go_by_hand
    update! by_hand: true, state: "done", refunded_at: nil
    payment.payable.refund_by_hand self
  end

  # Until there is money in the account, for one, which can take days. The board hears of it, and Stripe is asked again
  # each day.
  def wait_for(reason)
    waiting = ApplicationGateway::Unavailable.because(:refund_waiting, reason:)
    raise waiting if attempts < ATTEMPTS

    transaction do
      settle state: "pending", attempts: 0, due_at: 1.day.from_now
      Incident.leave waiting, key: incident_key, kind: incident_kind, record: self
    end
  end
end
