# Something for which the Casal can owe money to a person, such as what they paid from their own pocket. Each
# save puts it in the pending reimbursement of that person, or takes it out.
#
# The model has reimbursement_id and test_data, is named in Reimbursement::OWED, has a view
# gestio/reimbursements/_<record>, and defines owed, in yen and 0 when
# nothing is, and owed_to, the contact.
module Reimbursable
  extend ActiveSupport::Concern

  included do
    belongs_to :reimbursement, optional: true

    # One that is paid does not change by itself: the money has left.
    before_save :find_reimbursement, unless: :reimbursed?
    after_save -> { Reimbursement.pending.find_by(id: reimbursement_id_before_last_save)&.leave_if_empty }, if: :saved_change_to_reimbursement_id?
    after_destroy -> { reimbursement&.leave_if_empty }
  end

  def reimbursed? = !!reimbursement&.paid?

  # Called once the money was sent. A model that has to tell somebody overrides it.
  def money_sent(on:) = nil

  # What else is wrong with it is no reason to refuse a payment that was already made.
  def wait_again
    self.reimbursement = nil
    save! validate: false
  end

  private

  def find_reimbursement
    self.reimbursement = (Reimbursement.pending_of(owed_to, test_data:) if owed.positive?)
  end
end
