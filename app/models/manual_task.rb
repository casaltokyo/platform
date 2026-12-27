# A step of a manual, with how many days before the activity it has to be done.
class ManualTask < ApplicationRecord
  include CountedDays
  include ForMembers

  has_settings :name, :days_before, :responsible_id, :second_responsible_id, :role, :details

  belongs_to :manual

  before_validation -> { self.test_data = manual.test_data }, on: :create

  validates :days_before, presence: true

  scope :in_order, -> { order(days_before: :desc, id: :asc) }

  def same_work?(task) = days_before == task.days_before && Contact.fold(name) == Contact.fold(task.name)

  def copy_to(activity)
    activity.tasks.create!(**work, manual_task_id: id, due_on: activity.starts_at.to_date - days_before) unless activity.has?(self)
  end
end
