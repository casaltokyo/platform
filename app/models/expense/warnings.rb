# The causes for which the Generalitat refused expenses before, looked for in each one, and a receipt that
# is here twice. They are worked out each time and stop nobody: whoever approves reads them and decides.
class Expense::Warnings
  KINDS = %i[outside_period no_receipt no_number several_receipts overcharged individual_class unexplained duplicate]

  # A purchase further from its activity than this needs a word about what it was for.
  FAR = 30

  INDIVIDUAL = /\b(?:individual|particular)s?\b/i

  # details fills in the sentence that the board reads.
  Warning = Data.define(:kind, :details)

  class << self
    # By expense, with few queries for a whole list.
    def of(expenses)
      ActiveRecord::Associations::Preloader.new(records: expenses, associations: [:grant_year, :activity, :proposals, receipt_attachment: :blob]).call
      twins = twins_of(expenses)
      expenses.index_with { new(it, twins).to_a }
    end

    private

    # Those that can be the same receipt as one of these. One that was given back counts when it was reimbursed.
    def twins_of(expenses)
      others = Expense.where.not(state: "refused").or(Expense.where(reimbursement: Reimbursement.paid)).includes(receipt_attachment: :blob)
      files = ActiveStorage::Attachment.joins(:blob).where(record_type: Expense.name, name: "receipt", blob: {checksum: expenses.filter_map { it.receipt.blob&.checksum }})
      others.where(id: files.select(:record_id)).or(others.where(issued_on: expenses.filter_map(&:issued_on), total: expenses.filter_map(&:total))).to_a
    end
  end

  def initialize(expense, twins)
    @expense = expense
    @same_file, others = twins.excluding(expense).partition { it.receipt.attached? && it.receipt.blob.checksum == expense.receipt.blob&.checksum }
    @twins = @same_file + others.select { expense.total && [it.issued_on, it.total] == [expense.issued_on, expense.total] }
  end

  def to_a = KINDS.filter_map { |kind| (details = send(kind)) && Warning.new(kind:, details: (details == true) ? {} : details) }

  private

  delegate :activity, :budget_line, :description, :grant_line, :grant_year, :issued_on, :note, :paid_on, :total, to: :@expense

  # What was paid after the year has ended still counts, and what was paid before it does not.
  def outside_period
    return unless grant_year && issued_on

    outside = [(issued_on unless issued_on.between?(grant_year.starts_on, grant_year.ends_on)), (paid_on if paid_on&.before?(grant_year.starts_on))].compact.first
    {date: outside, year: grant_year.name} if outside
  end

  def no_receipt = !@expense.receipt.attached?

  # A receipt without a number is accepted when the number of its shop is there.
  def no_number = @expense.number.nil? && @expense.tax_id.nil?

  def several_receipts = @expense.several_receipts?

  def overcharged
    return unless total

    charged = [@expense, *@same_file.select(&:total)].sum { [it.cost_to_activity, it.cost_to_grant + it.charged_to_other_grant.to_i].max }
    return {charged:, total:} if charged > total

    read = @expense.reading&.total
    {charged: total, read:} if read && total > read
  end

  def individual_class = grant_line == "L3" && [description, note, budget_line].any? { it&.match? INDIVIDUAL }

  def unexplained
    return if activity.nil? || note

    activity.dated? ? far_from_activity? : budget_line.nil?
  end

  def duplicate = ({twins: @twins} if @twins.any?)

  def far_from_activity? = issued_on.before?(activity.starts_at.to_date - FAR) || issued_on.after?(activity.ends_at.to_date + FAR)
end
