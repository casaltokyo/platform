class Lesson < ApplicationRecord
  include Sensitive

  belongs_to :lesson_pack, inverse_of: :lessons
  belongs_to :marked_by, class_name: "Member", optional: true
  belongs_to :personal_link, optional: true

  validates :given_on, presence: true
  validates :given_on, comparison: {greater_than_or_equal_to: ->(lesson) { lesson.lesson_pack.offered_on }, less_than_or_equal_to: -> { Date.current }}, if: :given_on

  def marked_today? = created_at.to_date == Date.current
end
