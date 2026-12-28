# The file of a receipt that a member sent with the bot. Its link stops working after some hours, so it is copied at
# once, into an expense that the member then completes in the workspace.
class DiscordReceipt < ApplicationRecord
  include Claimable

  # Discord takes no answer to a command that is older.
  ANSWERED_WITHIN = 15.minutes
  KEPT_FOR = 30.days

  belongs_to :member
  belongs_to :expense, optional: true

  after_update_commit -> { carry_out_later }, if: -> { saved_change_to_state? }

  # Nil for one that is here or on its way already. One that could not be copied can be sent again.
  def self.take(attachment, member:, reply_token:)
    transaction do
      receipt = find_or_initialize_by(outside_id: attachment.fetch("id"))
      next if receipt.persisted? && (receipt.expense || receipt.pending? || receipt.in_progress?)

      receipt.tap { it.update! member:, reply_token:, filename: attachment.fetch("filename"), url: attachment.fetch("url"), sent_at: Time.current, state: "pending", attempts: 0, due_at: Time.current }
    end
  end

  # Once the file is in an expense, the row only keeps the same message from being taken twice.
  def self.forget_old = where(state: %w[done failed], updated_at: ..KEPT_FOR.ago).destroy_all.size

  def finish!(**) = super(url: nil, reply_token: nil)

  private

  def work
    refusal = copy unless expense
    return tell_of_expense unless refusal

    # Nobody would know that the file was lost.
    raise ApplicationGateway::Refused, refusal unless answerable?
    reply DiscordMessage.new(DiscordInteraction.text("receipts.refused", name: filename, reason: refusal), only_you: true)
  end

  # Gives a sentence for the member when the file cannot be a receipt.
  def copy
    gateway.copy(url) do |file|
      upload = ActionDispatch::Http::UploadedFile.new(tempfile: file, filename:)
      expense = Expense.begin_with(upload, by: member) { update! expense_id: it.id }
      expense.errors.map(&:message).join(" ").presence
    end
  rescue ApplicationGateway::Refused => error
    error.message
  end

  # It is in the workspace also when Discord takes no answer.
  def tell_of_expense
    return unless answerable?

    complete = BoardNotice::Kind["expense_sent"].link(expense).merge(label: DiscordInteraction.text("receipts.complete"))
    reply DiscordMessage.new(DiscordInteraction.text("receipts.kept", name: filename), buttons: [complete], only_you: true)
  rescue ApplicationGateway::Refused => error
    logger.warn "A receipt was kept, and Discord took no answer: #{error.message}"
  end

  def answerable? = sent_at.after?(ANSWERED_WITHIN.ago)
  def reply(message) = gateway.reply(message, token: reply_token)
  def gateway = DiscordGateway.current(part: :discord)
end
