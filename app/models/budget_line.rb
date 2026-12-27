# What something is expected to cost. An expense of the activity belongs to the line whose name it has in
# budget_line. Without a price nobody has said yet how much.
class BudgetLine < ApplicationRecord
  include PlanPiece

  has_settings :name, :price, :quantity, :note

  validates :price, numericality: {only_integer: true, greater_than_or_equal_to: 0}, allow_nil: true
  validates :quantity, numericality: {only_integer: true, greater_than: 0}
  # It is that of an expense too.
  validates :name, length: {maximum: Expense::LONGEST_TEXT}

  after_update :rename_in_expenses, if: -> { saved_change_to_name? && owner.is_a?(Activity) }

  def planned = price && price * quantity

  def self.key_of(name) = Contact.fold(name)

  private

  # With the version, so that a form that is open does not bring the old name back.
  def rename_in_expenses
    ids = owner.expenses.where.not(budget_line: nil).select { self.class.key_of(it.budget_line) == self.class.key_of(name_before_last_save) }.map(&:id)
    Expense.where(id: ids).update_all ["budget_line = ?, version = version + 1", name]
  end
end
