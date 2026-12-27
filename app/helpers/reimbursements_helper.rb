module ReimbursementsHelper
  def payment_in_words(reimbursement)
    t "gestio.reimbursements.payment", day: l(reimbursement.paid_on, format: :long), name: reimbursement.paid_by.name,
      method: t(reimbursement.payment_method, scope: "gestio.reimbursements.payment_methods")
  end
end
