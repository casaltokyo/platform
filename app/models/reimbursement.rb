# What the Casal owes to one person, or has paid back. Everything that is owed to somebody waits in the same
# one until a member says that the money was sent. See Reimbursable.
#
# How the money was sent, on what day and by whom is all it keeps: never the number of an account.
class Reimbursement < ApplicationRecord
  include Sensitive

  OWED = %i[expenses refunds]

  PAYMENT_METHODS = %w[transfer cash other]

  # Something that the person who paid had read is not owed any more, or is another amount.
  Conflict = Class.new(StandardError)

  def self.refusal(reason) = ->(*) { I18n.t(reason, scope: "gestio.reimbursements.refusals", locale: :ca) }

  # Without one once the contact is deleted.
  belongs_to :contact, optional: true
  belongs_to :paid_by, class_name: "Member", optional: true
  OWED.each { |name| has_many name, dependent: :restrict_with_exception }

  encrypts :person

  enum :state, %w[pending paid].index_by(&:itself), default: "pending"

  normalizes :payment_method, with: -> { it.presence }

  validates :contact, presence: true, if: :pending?
  validates :amount, :person, presence: true, if: :paid?
  validates :paid_by, :paid_on, :payment_method, presence: true, if: :paid?
  validates :payment_method, inclusion: PAYMENT_METHODS, allow_nil: true
  validates :paid_on, comparison: {less_than_or_equal_to: -> { Date.current }, message: Expense.refusal(:in_the_future)}, if: -> { paid_on && paid_on_changed? }
  validates :paid_on, comparison: {greater_than: -> { Expense::OLDEST.ago.to_date }, message: Expense.refusal(:too_old)}, if: -> { paid_on && paid_on_changed? }

  scope :for_list, -> { includes(*OWED, contact: :identity) }
  scope :last_paid_first, -> { paid.order(paid_on: :desc, id: :desc) }

  # Once what it paid is gone.
  def self.forget_old
    paid.where(paid_on: ...CasalYear.kept_from).where.missing(*OWED).find_each.count(&:destroy!)
  end

  class << self
    def pending_of(contact, test_data:)
      find_or_create_by!(contact:, state: "pending") { it.test_data = test_data }.tap { it.now_holds test_data: }
    end
  end

  # What is real stays when the invented data is deleted, so one that holds both is real.
  def now_holds(test_data:) = (update!(test_data: false) if self.test_data && !test_data)

  def items = OWED.flat_map { public_send(it).to_a }.sort_by(&:id)

  # What is owed now. For one that is paid it can be another amount than what was sent.
  def owed = items.sum(&:owed)

  def name = paid? ? person : contact.label

  # What somebody who pays has read.
  def mark = items.map { mark_of(it) }.join(" ")

  def read_in(seen) = items.select { mark_of(it).in? seen.split }

  # Says whether it was done, so a button that is pressed twice pays once. Only what was read is paid: the money
  # was sent before this is recorded, and what came meanwhile waits in a new one.
  def pay(seen:, **fields)
    paid_now = with_lock do
      next errors.add(:base, :paid_meanwhile, message: self.class.refusal(:paid_meanwhile)) && false unless pending?
      raise Conflict if (seen.split - mark.split).any?

      read = read_in(seen)
      later = items - read
      next false unless update(**fields, state: "paid", amount: read.sum(&:owed), person: contact.label)

      later.each(&:wait_again)
      read.each { it.money_sent on: paid_on }
      reload
      true
    end
    self.state = state_in_database unless paid_now
    paid_now
  end

  # A refund whose payment is gone cannot wait again.
  def can_be_undone? = paid? && refunds.all?(&:payment)

  # For one that was marked by mistake. What is still owed waits again, with what came meanwhile.
  def undo_payment
    with_lock do
      next false unless can_be_undone?

      # In memory they would still see this one.
      items.each(&:wait_again)
      reload.destroy!
      true
    end
  end

  def take_in(other)
    other.items.each { it.update_columns reimbursement_id: id }
    now_holds test_data: other.test_data
    other.reload.destroy!
  end

  def leave_if_empty = (destroy! if pending? && items.empty?)

  private

  # A digest, because the form sends it and the log keeps what forms send.
  def mark_of(item) = Digest::SHA256.hexdigest("#{item.id}:#{item.owed}")
end
