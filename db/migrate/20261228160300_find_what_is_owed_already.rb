# Those that were approved before there were reimbursements.
class FindWhatIsOwedAlready < ActiveRecord::Migration[8.1]
  def up
    [Expense, Reimbursement].each(&:reset_column_information)
    Expense.approved.where(payment_method: "own_pocket", reimbursement_id: nil).find_each { it.save!(validate: false) }
  end

  def down
  end
end
