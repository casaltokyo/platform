# Lets one person without an account do one task: `task` says which, and `subject` is the record it
# is about. The secret is not stored: it comes from the row's id and the server's key.
class PersonalLink < ApplicationRecord
  belongs_to :subject, polymorphic: true
  belongs_to :added_by, class_name: "Member", default: -> { Current.member }
  belongs_to :cancelled_by, class_name: "Member", optional: true

  invented_with :subject

  has_many :expenses, dependent: :restrict_with_exception
  has_many :lessons, dependent: :nullify
  has_many :openings, class_name: "PersonalLink::Opening", dependent: :delete_all
  has_many :photo_senders, dependent: :nullify

  validates :expires_at, :person, :task, presence: true

  scope :usable, -> { where(cancelled_at: nil, expires_at: Time.current..) }

  generates_token_for :opening

  def self.open(secret, task:) = usable.where(task:).find_by_token_for(:opening, secret)

  # Who had it. One with which receipts were sent goes after them.
  def self.forget_old
    where("COALESCE(cancelled_at, expires_at) <= ?", Retention::PARTICIPATION.ago).where.missing(:expenses).find_each.count(&:destroy!)
  end

  def secret = generate_token_for(:opening)
  # The first one stays, to say who did it.
  def cancel(by:) = with_lock { update! cancelled_at: Time.current, cancelled_by: by unless cancelled_at }
end
