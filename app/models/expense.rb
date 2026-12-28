# What somebody paid for the Casal, with its receipt. A photo begins it as a draft, the person who paid
# says what it was for and sends it, and a member approves it or gives it back with the reason. Only an
# approved one counts.
#
# One with an outside_entity was paid by another group: it can count for the grant, and is in no sum of the
# money of the Casal.
#
#   expense = Expense.begin_with(photo, by: member)
#   expense.submit(seen: expense.version, activity_choice: activity.id, total: 1_100, ...)
#   expense.approve(by: treasurer, seen: expense.version)
#
# submit, approve and the others that change it say whether that was done. seen is the version that the person
# had read: another one by now raises Expense::Conflict.
class Expense < ApplicationRecord
  include HasProposals
  include Importable
  include Reimbursable

  class Conflict < StandardError
    def initialize = super("The expense has changed since it was opened")
  end

  # The kinds that the board uses, each with the type that the form of the Generalitat has for it.
  CATEGORIES = {
    "food" => "SUBMINISTRAMENT", "material" => "SUBMINISTRAMENT", "fees" => "SERVEI PROFESSIONAL", "venue" => "SERVEI GENERAL", "equipment" => "SERVEI GENERAL",
    "transport" => "SERVEI GENERAL", "it" => "SERVEI GENERAL", "promotion" => "SERVEI GENERAL", "roses" => "SUBMINISTRAMENT", "taxes" => "ALTRES", "facility_fee" => "SERVEI GENERAL"
  }
  OFFICIAL_TYPES = ["SERVEI PROFESSIONAL", "DESPESA PERSONAL", "ASSEGURANÇA", "SUBMINISTRAMENT", "SERVEI GENERAL", "ALTRES"]
  PAYMENT_METHODS = %w[casal own_pocket]

  # The limits of a cell in the form of the Generalitat. The name of the activity goes before the note.
  LONGEST_TEXT = 255
  LONGEST_NOTE = 1_000

  # A typing mistake in the year would otherwise begin a grant year.
  OLDEST = 3.years

  # What a member approves. A change in one of them asks for the approval again. The amounts charged to a grant
  # are not here: the treasurer moves them between many expenses when the grant is justified.
  APPROVED_FIELDS = %w[activity_id issued_on payment_method supplier total]

  # What the treasurer worked out for one total.
  AMOUNTS = %w[charged_to_activity charged_to_grant charged_to_other_grant tax]

  # Nobody counts on it yet, or it was given back.
  UNSENT = %w[draft refused]

  # What a refused change must not leave in memory.
  STATE_FIELDS = %w[decided_at decided_by_id refusal_reason state submitted_at]

  # What somebody from outside can read is in both languages, and the rest only in that of the workspace.
  def self.refusal(reason) = ->(*) { I18n.t(reason, scope: "expenses.refusals", default: nil) || I18n.t(reason, scope: "gestio.expenses.refusals", locale: :ca) }

  # With the version, so that a form that is open does not bring the old name back.
  def self.rename_budget_line(ids, to:) = where(id: ids).update_all(["budget_line = ?, version = version + 1", to])

  belongs_to :submitted_by, class_name: "Member", optional: true
  belongs_to :outside_entity, optional: true
  belongs_to :personal_link, optional: true
  belongs_to :decided_by, class_name: "Member", optional: true
  belongs_to :activity, optional: true
  belongs_to :grant_year, optional: true

  invented_with :outside_entity
  has_many :board_notices, as: :subject, dependent: :delete_all

  has_one_attached :receipt
  # The receipt as every browser can show it. A PDF has none.
  has_one_attached :picture
  has_one_attached :payment_proof

  enum :state, %w[draft sent approved refused].index_by(&:itself), default: "draft"

  normalizes :budget_line, :description, :left_out_because, :number, :other_grant, :supplier, with: -> { it.squish.presence }
  normalizes :category, :grant_line, :grant_year_id, :note, :official_type, :payment_method, with: -> { it.strip.presence }
  normalizes :currency, with: -> { it.strip.upcase.presence || "JPY" }
  # As printed, a Japanese number can have wide digits and hyphens.
  normalizes :tax_id, with: -> { it.unicode_normalize(:nfkc).upcase.gsub(/[\s-]/, "").presence }

  before_validation :settle_grant
  # After the line above, which finds the activity of what has no date.
  before_validation :follow_mark_of_activity, if: :activity_id_changed?, unless: :outside?
  before_update -> { self.version += 1 }
  after_update :pass_mark_on, if: :saved_change_to_test_data?

  validates :description, :issued_on, :supplier, :total, presence: true, unless: :draft?
  validates :submitted_by, presence: true, unless: :outside?
  validates :personal_link, presence: true, if: :outside?
  # The board can explain a receipt that was lost. Of a payment of others, it is all there is.
  validate -> { add_refusal :receipt, :no_receipt }, if: -> { outside? && !receipt.attached? && @refusals.blank? }
  # Somebody from outside does not know every activity, and then the treasurer chooses it.
  validates :activity_choice, presence: {message: refusal(:no_activity)}, if: -> { approved? || (!draft? && !outside?) }
  validates :payment_method, presence: {message: refusal(:no_payment_method)}, unless: -> { draft? || outside? }
  validates :payment_method, absence: {message: refusal(:paid_outside)}, if: :outside?
  validates :budget_line, :description, :left_out_because, :number, :other_grant, :supplier, length: {maximum: LONGEST_TEXT}
  validates :category, inclusion: CATEGORIES.keys, allow_nil: true
  validates :currency, format: /\A[A-Z]{3}\z/
  validates :grant_line, inclusion: GrantLine::ALL, allow_nil: true
  validates :official_type, inclusion: OFFICIAL_TYPES, allow_nil: true
  validates :payment_method, inclusion: PAYMENT_METHODS, allow_nil: true
  validates :issued_on, comparison: {less_than_or_equal_to: -> { Date.current }, message: refusal(:in_the_future)}, if: -> { issued_on && issued_on_changed? }
  validates :issued_on, comparison: {greater_than: -> { OLDEST.ago.to_date }, message: refusal(:too_old)}, if: -> { issued_on && issued_on_changed? }
  validates :paid_on, comparison: {less_than_or_equal_to: -> { Date.current }, message: refusal(:in_the_future)}, if: -> { paid_on && paid_on_changed? }
  validates :total, numericality: {only_integer: true, greater_than: 0}, allow_nil: true
  validates :foreign_total, numericality: {greater_than: 0}, allow_nil: true
  validates :charged_to_activity, :charged_to_grant, :charged_to_other_grant, :tax, numericality: {only_integer: true, greater_than_or_equal_to: 0}, allow_nil: true
  validates :other_grant, presence: true, if: -> { charged_to_other_grant.to_i.positive? }
  validates :refusal_reason, presence: {message: refusal(:no_reason)}, if: :refused?
  validate :grant_year_is_known, unless: :draft?
  validate :tax_id_is_whole
  validates :tax_id, length: {maximum: 30}
  validate :note_fits
  validate :nothing_above_the_receipt, if: :total
  validate { @refusals&.each { |file, refusal| errors.add file, refusal } }

  # Also when a correction takes back the approval.
  after_save -> { board_notices.create! kind: "expense_sent" }, if: -> { saved_change_to_state?(to: "sent") && !EdgeTags.importing }

  scope :latest_first, -> { order(issued_on: :desc, id: :desc) }
  scope :for_list, -> { includes(:outside_entity, :personal_link, :submitted_by, activity: :current_editions) }
  # Paid with the money of the Casal, or owed by it.
  scope :of_the_casal, -> { where(outside_entity_id: nil) }

  class << self
    # Those of a year that nobody has to account for any more, without what is still owed.
    def forget_old
      from = CasalYear.kept_from
      where(issued_on: ...from).or(where(issued_on: nil, created_at: ...from.beginning_of_day))
        .and(where(reimbursement: nil).or(where(reimbursement: Reimbursement.paid))).find_each.count(&:destroy!)
    end

    # A photo or a PDF that somebody uploads, or nil when there is no receipt. By a member, or with the link of
    # an outside entity. The block runs in the transaction that saves it.
    def begin_with(upload, by: nil, personal_link: nil)
      new(submitted_by: by, personal_link:, outside_entity: personal_link&.subject, test_data: personal_link.present? && (personal_link.test_data || Part.trying?)).tap do |expense|
        expense.receipt_arrival = Arrival.new(upload) if upload
        saved = transaction { expense.save.tap { yield expense if it && block_given? } }
        expense.read_receipt if saved
      end
    end
  end

  def given_for(_purpose) = {receipt:}

  def outside? = outside_entity_id?

  def sender = outside? ? "#{personal_link.person} (#{outside_entity.name})" : submitted_by.name

  def owed = (approved? && payment_method == "own_pocket") ? cost_to_activity : 0
  def owed_to = submitted_by.contact

  # What was typed, or what is stored: the identifier of an activity, or one of the purposes of the two
  # that have no date. The date of the receipt says of which grant year that one is.
  def activity_choice = @purpose || activity&.purpose || activity_id

  def activity_choice=(choice)
    @purpose = choice.presence_in(Activity::PURPOSES)
    self.activity = Activity.dated.find_by(id: choice) unless @purpose
  end

  def receipt_arrival=(arrival)
    return unless arrive(:receipt, arrival)

    self.receipt = arrival.file
    self.picture = arrival.picture
  end

  def payment_proof_arrival=(arrival)
    self.payment_proof = arrival.file if arrive(:payment_proof, arrival)
  end

  # Whoever sends it is not always who paid, who began it with the photo.
  def submit(seen:, receipt_arrival: nil, **fields)
    submitted = change(seen:, from: UNSENT) do
      self.receipt_arrival = receipt_arrival if receipt_arrival
      assign_attributes(**fields, state: "sent", submitted_at: Time.current, refusal_reason: nil, decided_by: nil, decided_at: nil)
      assign_attributes AMOUNTS.excluding(changed).index_with(nil) if total_changed?
      next false unless save

      discard_undecided_proposals(by: nil) if receipt_arrival
      close_incidents_of_failed_proposals
    end
    read_receipt if submitted && receipt_arrival
    submitted
  end

  # What the treasurer completes. reading is the proposal that was on the screen, and the save confirms it.
  def correct(by:, seen:, reading: nil, **fields)
    change(seen:, from: %w[sent approved]) do
      assign_attributes(**fields)
      withdraw_approval if approved? && approved_fields_changed?
      save && confirm_reading(reading, by:)
    end
  end

  def approve(by:, seen:, reading: nil, **fields)
    change(seen:, from: %w[sent]) do
      assign_attributes(**fields, state: "approved", decided_by: by, decided_at: Time.current)
      save && confirm_reading(reading, by:)
    end
  end

  def refuse(by:, seen:, reason:)
    change(seen:, from: %w[sent approved]) do
      update(state: "refused", refusal_reason: reason.strip, decided_by: by, decided_at: Time.current)
    end
  end

  def replace_receipt(arrival, by:, seen:)
    replaced = change(seen:, from: self.class.states.keys) do
      self.receipt_arrival = arrival
      withdraw_approval if approved?
      save && discard_undecided_proposals(by:)
    end
    read_receipt if replaced
    replaced
  end

  def delete_unsent(seen:)
    change(seen:, from: UNSENT) do
      next add_refusal(:base, :reimbursed) && false if reimbursed?

      destroy!
    end
  end

  # Outside the change that brings the file, which is written to the disk only when that is committed.
  def read_receipt
    propose :receipt_reading if receipt.attached? && OpenRouterGateway.ready?(part: :expenses)
  end

  def reading_asked = proposals.max_by(&:id)

  # How far the assistant is, as long as nobody has decided about its answer.
  def reading_stage
    asked = reading_asked
    return if asked.nil? || asked.accepted? || asked.discarded?
    return "failed" if asked.failed?

    asked.done? ? "read" : "working"
  end

  # What the assistant read in the file that is here now, also when nobody has confirmed it.
  def reading
    asked = reading_asked
    Reading.new(asked.answer) if asked&.done? && !asked.discarded? && asked.about_file?(:receipt, receipt.blob)
  end

  def reading_to_confirm = (reading if reading_asked&.decision.nil?)

  # For the form: what is still empty gets what was read. Nothing is saved.
  def fill_in_from_reading(except: [])
    read = reading_to_confirm&.fields.to_h
    fields = read.except(*except).select { |field, _| self[field].blank? || (field == :currency && currency_unsaid?) }
    # An amount says nothing next to the currency of another one.
    fields.delete :foreign_total unless [currency, fields[:currency]].include?(read[:currency])
    assign_attributes fields
    fields.keys
  end

  def unsent? = state.in?(UNSENT)
  def can_be_deleted? = unsent? && !reimbursed?

  def eligible? = left_out_because.nil?

  # What the form of the Generalitat says in its column for notes.
  def note_with_activity = [activity&.name, note].compact_blank.join(": ")

  # Without a word of the treasurer, the whole receipt.
  def cost_to_activity = charged_to_activity || total
  def cost_to_grant = left_out_because ? 0 : charged_to_grant || [cost_to_activity, total - charged_to_other_grant.to_i].min

  def warnings = Warnings.of([self]).fetch(self)

  # Its activity turned out to be real. One from outside has its mark from the trial in which it was sent.
  def keep_for_good
    self.test_data = false unless outside?
    save! validate: false
  end

  private

  # One that was corrected from an invented activity to a real one is real. One from outside never takes the mark of its
  # activity, because nobody could tell it afterwards from that of a trial.
  def follow_mark_of_activity
    if activity&.test_data then self.test_data = true
    elsif Activity.exists?(id: activity_id_was, test_data: true) then self.test_data = false
    end
  end

  def pass_mark_on
    proposals.update_all(test_data:)
    reimbursement&.now_holds(test_data:)
  end

  def change(seen:, from:)
    done = with_lock do
      raise Conflict unless version.to_s == seen.to_s
      next add_refusal(:base, :decided_meanwhile) && false unless state.in? from

      @typed = nil
      yield
    end
    unless done
      restore_attributes STATE_FIELDS
      # The form sends its fields again, and what followed would then pass for a choice.
      assign_attributes @typed if @typed
    end
    !!done
  end

  # Yen is what it says until somebody writes another one.
  def currency_unsaid? = currency == "JPY" && foreign_total.nil?

  def add_refusal(field, reason) = errors.add(field, reason, message: self.class.refusal(reason))

  def arrive(file, arrival)
    @refusals = {**@refusals.to_h, file => arrival.refusal}.compact
    !arrival.refusal
  end

  def withdraw_approval = assign_attributes(state: "sent", decided_by: nil, decided_at: nil)

  def approved_fields_changed?
    # The activity of a purpose is only known once the date is.
    settle_grant
    changed.intersect?(APPROVED_FIELDS)
  end

  # What follows from the activity, the date and the category, as long as nobody has said something else.
  def settle_grant
    return if issued_on.nil? || (issued_on_changed? && !issued_on.between?(OLDEST.ago.to_date.tomorrow, Date.current))

    @typed ||= slice(:grant_line, :grant_year_id, :official_type)
    settle_grant_year
    self.grant_line = GrantLine.of(activity) if activity_id_changed? && !grant_line_changed? && grant_line == GrantLine.of(Activity.find_by(id: activity_id_was))
    self.official_type = CATEGORIES[category] if category_changed? && !official_type_changed? && official_type == CATEGORIES[category_was]
  end

  def settle_grant_year
    purpose = @purpose || activity&.purpose
    date = purpose ? issued_on : activity&.starts_at&.to_date
    self.grant_year = date && GrantYear.covering(date) if grant_year_to_follow?(purpose)
    self.activity = grant_year.standing_activities.find_by!(purpose:) if purpose && grant_year
  end

  # Without an activity there is no year to follow, so one that is there was chosen.
  def grant_year_to_follow?(purpose)
    return false if grant_year_id_changed?
    return true if grant_year_id.nil?

    before = Activity.find_by(id: activity_id_was)
    return false if before.nil?
    return false unless issued_on_changed? || activity_id_changed? || purpose != before.purpose

    GrantYear.of(before.purpose ? issued_on_was : before.starts_at.to_date)&.id == grant_year_id
  end

  # It follows from the activity and the date, so without them nobody has to hear of it.
  def grant_year_is_known
    add_refusal :grant_year_id, :no_grant_year if grant_year.nil? && activity_choice && errors.exclude?(:issued_on)
  end

  # Others, such as those of companies abroad, have another shape.
  def tax_id_is_whole
    add_refusal :tax_id, :tax_id_not_whole if tax_id&.match?(/\AT?\d+\z/) && !tax_id.match?(/\AT?\d{13}\z/)
  end

  def note_fits
    left = LONGEST_NOTE - (note_with_activity.length - note.to_s.length)
    errors.add :note, :too_long, count: left if note.to_s.length > left
  end

  def nothing_above_the_receipt
    add_refusal :tax, :above_total if tax.to_i > total
    add_refusal :charged_to_activity, :above_total if charged_to_activity.to_i > total
    add_refusal :charged_to_grant, :above_activity if charged_to_grant.to_i > cost_to_activity
    add_refusal :charged_to_other_grant, :grants_above_total if charged_to_grant.to_i + charged_to_other_grant.to_i > total
  end

  # Only the one that was on the screen: another has not been read by anybody.
  def confirm_reading(id, by:)
    proposals.to_decide.where(id:).find_each { it.accept by: }
    close_incidents_of_failed_proposals
  end
end
