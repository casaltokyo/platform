# One text of a conversation: what somebody from outside wrote, or an answer of the Casal. It is always plain text.
class Message < ApplicationRecord
  include Sensitive

  LONGEST_ANSWER = 20_000
  TIDY = -> { it.gsub(/\r\n?/, "\n").strip }

  belongs_to :conversation, inverse_of: :messages
  belongs_to :member, optional: true
  has_one :dispatch, dependent: :destroy

  enum :kind, %w[received answer].index_by(&:itself), validate: true

  encrypts :body
  normalizes :body, with: TIDY

  validates :body, presence: true, length: {maximum: LONGEST_ANSWER}, if: :answer?

  # The name that mail programs know the answer by. It is the same on each try, so that a mail that leaves twice
  # is one message for most of them.
  def mail_id = "#{id}@casal.tokyo"
end
