# Money that an activity brings in besides its sign-ups, such as the sales of a stall. A member types it in, also what was
# charged with Square, and it is income of the grant year of the activity, whatever day it came.
class OtherIncome < ApplicationRecord
  WAYS = Payment::BY_HAND

  belongs_to :activity, inverse_of: :other_incomes
  belongs_to :added_by, class_name: "Member"

  normalizes :description, with: -> { it.squish.presence }

  before_validation -> { self.test_data = activity.test_data }, on: :create

  validates :description, presence: true, length: {maximum: 200}
  validates :amount, numericality: {only_integer: true, greater_than: 0, less_than: 100_000_000}
  validates :way, inclusion: WAYS
  validates :received_on, presence: true
  validates :received_on, comparison: {less_than_or_equal_to: -> { Date.current }, message: Expense.refusal(:in_the_future)}, if: -> { received_on && received_on_changed? }
  validates :received_on, comparison: {greater_than: -> { Expense::OLDEST.ago.to_date }, message: Expense.refusal(:too_old)}, if: -> { received_on && received_on_changed? }

  scope :latest_first, -> { order(received_on: :desc, id: :desc) }
end
