# One text of a conversation: what somebody from outside wrote, an answer of the Casal, or a note among its members,
# which never leaves in a mail. It is always plain text.
class Message < ApplicationRecord
  include HasProposals
  include Sensitive

  LONGEST_ANSWER = 20_000
  MOST_IN_THREAD = 6
  TIDY = -> { it.gsub(/\r\n?/, "\n").strip }

  belongs_to :conversation, inverse_of: :messages
  delegate :test_data, to: :conversation
  belongs_to :member, optional: true
  has_one :dispatch, dependent: :destroy
  # Of anybody, so they are only downloaded: PrivateFilesController.
  has_many_attached :files

  enum :kind, %w[received answer note].index_by(&:itself), validate: true

  encrypts :body, :name
  normalizes :body, with: TIDY

  validates :body, presence: true, length: {maximum: LONGEST_ANSWER}, if: -> { answer? && !from_mail? }

  QUOTED = /(?:\n[^\n]*[:：][ \t]*)?(?:\n[ \t]*)*(?:\n>[^\n]*(?:\n[ \t]*)*)+\z/

  # Those that we sent have our own name, and the others the one that they came with.
  def self.of_mails(mail_ids)
    ours = mail_ids.filter_map { it.delete_suffix("@casal.tokyo") if it.end_with?("@casal.tokyo") }
    where(mail_id: mail_ids).or(where(kind: "answer", mail_id: nil, id: ours)).order(:id)
  end

  # The person wrote it, so the assistant gets it as it is. Nothing that others wrote goes with it, or it would stay
  # there when they ask to be forgotten.
  def given_for(_purpose)
    thread = conversation.shared_messages.includes(:dispatch).where(id: ..id).reject(&:lost?).last(MOST_IN_THREAD)
    {subject: conversation.subject, thread: thread.map { {from: it.answer? ? "casal" : "person", text: it.new_text.truncate(LONGEST_ANSWER)} }}
  end

  # No more once somebody answered before the assistant did, or something newer came.
  def waits_for?(_proposal) = conversation.reload.waits_for_reading_of?(self)

  def proposal_answered(proposal)
    proposal.discard by: nil unless waits_for? proposal
  end

  # Whether the assistant gets all of it. A file never goes.
  def seen_whole_by_assistant? = new_text.length <= LONGEST_ANSWER && files.none?

  # Nil until the assistant has read it, and once somebody has decided.
  def reading
    asked = proposals.max_by(&:id)
    Reading.new(asked) if asked&.done? && asked.decision.nil?
  end

  def being_read? = proposals.max_by(&:id).then { it&.pending? || it&.in_progress? }

  # The name that mail programs know the answer by. It is the same on each try, so that a mail that leaves twice
  # is one message for most of them.
  def mail_id = super || ("#{id}@casal.tokyo" if answer?)

  # An answer of ours that never arrived.
  def lost? = !!dispatch&.failed?

  # Not written in the workspace.
  def from_mail? = self[:mail_id].present?

  def writer = name || email_address

  # What the person wrote, and the older mail that their program put below.
  def new_text = body.sub(QUOTED, "")
  def quoted_text = body[QUOTED].to_s.strip.presence
end
