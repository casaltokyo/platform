# What somebody wrote in the contact form. It waits here until it is in the inbox or, while that part is off, in the
# mail to the board, and then goes away.
class ContactMessage < ApplicationRecord
  include Claimable
  include Sensitive
  include SentByVisitor

  FORM = "contact"
  LONGEST = 10_000

  # The form asks for it, and the database too.
  belongs_to :contact, optional: true

  encrypts :name, :subject, :body

  normalizes :body, with: Message::TIDY

  validates :body, presence: true, length: {maximum: LONGEST}, on: :create

  before_validation -> { self.name = full_name }, on: :create

  def self.forget_old = where(created_at: ...Conversation::KEPT_FOR.ago).find_each.count(&:destroy!)

  def finish!(**)
    transaction do
      super
      destroy!
    end
  end

  private

  def keep_for(contact) = update(contact:, test_data: trial_by?(contact))

  def work_and_finish
    return super unless Part.on?(:inbox)

    transaction do
      Conversation.begin_with(body, subject:, contact:, email_address:, name:, language:, test_data:)
      finish!
    end
  end

  def work = ContactMessageMailer.to_board(self).deliver_now
end
