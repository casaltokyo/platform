# A paid pack that ends before its lessons do: the pupil leaves, or the Casal cannot give them. Whoever leaves before
# the first lesson gets everything back, and so does the rest of the lessons when it is the Casal that fails. In any
# other case a member decides how many of the lessons that are left are paid back, also when a member gave back a part
# before: nobody wrote down whether that was for lessons.
module LessonPack::Stopping
  extend ActiveSupport::Concern

  REASONS = {"pupil" => "requested", "casal" => "lessons_not_given"}

  included do
    belongs_to :stopped_by, class_name: "Member", optional: true

    encrypts :note
    normalizes :note, with: -> { it.gsub("\r\n", "\n").strip.presence }
    validates :note, length: {maximum: Refund::LONGEST_NOTE}
  end

  def can_be_stopped? = paid? && left.positive?

  # An expired pack was not left before its first lesson: it was not used.
  def all_goes_back? = lessons.none? && !expired? && !last_payment.nil? && !last_payment.returned_by_member?

  def member_decides?(because) = last_payment.nil? || last_payment.returned_by_member? || (because != "casal" && !all_goes_back?)

  # In whole yen, rounded up, and never more than what has not gone back yet. The money of one that was paid before this
  # platform is not here, so a member gives it back by hand and says so in the note.
  def value_of(number) = [(price * number).ceildiv(lesson_count), last_payment&.can_go_back || 0].min

  def mark_to_stop = [left, last_payment&.can_go_back, all_goes_back?].join("/")

  # number is how many lessons are paid back. It counts only when that is for the member to decide.
  def stop(by:, seen:, because: nil, number: nil, note: nil)
    change do
      next refuse(:changed_meanwhile) unless can_be_stopped? && seen == mark_to_stop
      next refuse_to_member(:because) unless REASONS.key?(because)

      number = 0 if last_payment.nil?
      number = member_decides?(because) ? Integer(number, exception: false) : left
      next refuse_to_member(:how_many) unless number&.between?(0, left)
      next refuse_to_member(:no_note) if number < left && note.blank?
      next restore_attributes && false unless update(state: "stopped", stopped_at: Time.current, stopped_by: by, stopped_because: because, note:)

      amount = value_of(number)
      refund = last_payment.return_money(REASONS.fetch(because), amount:, by:) if amount.positive?
      messages.create!(kind: "stopped", refund:)
    end
  end

  def refund_of_stop = messages.find(&:stopped?)&.refund

  private

  def refuse_to_member(reason) = refuse(reason, message: self.class.refusal(reason))
end
