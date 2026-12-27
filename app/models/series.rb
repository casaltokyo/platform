# An activity that comes back every year, such as the calçotada. It holds the one of each year together.
class Series < ApplicationRecord
  has_settings :name

  has_many :activities, dependent: :nullify
  has_many :recaps, through: :activities
  has_one :manual, dependent: :restrict_with_error

  normalizes :name, with: -> { it.squish }

  validates :name, presence: true, length: {maximum: 100}, uniqueness: true

  scope :in_order, -> { order(:name) }

  def last_activity = activities.dated.not_cancelled.order(:starts_at, :id).last
end
