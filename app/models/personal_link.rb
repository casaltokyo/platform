# Lets one person without an account do one task: `task` says which, and `subject` is the record it
# is about. The secret is not stored: it comes from the row's id and the server's key.
class PersonalLink < ApplicationRecord
  belongs_to :subject, polymorphic: true
  belongs_to :added_by, class_name: "Member", default: -> { Current.member }
  belongs_to :cancelled_by, class_name: "Member", optional: true

  validates :person, :task, presence: true

  scope :usable, -> { where(cancelled_at: nil).merge(where(expires_at: nil).or(where(expires_at: Time.current..))) }

  generates_token_for :opening

  def self.open(secret, task:) = usable.where(task:).find_by_token_for(:opening, secret)

  def secret = generate_token_for(:opening)
  def cancel(by:) = update!(cancelled_at: Time.current, cancelled_by: by)
end
