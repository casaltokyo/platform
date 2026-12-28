# Something that a member has to do by a day: a step of an activity, or what the application cannot do by
# itself. Any part asks for one with a line, about a record that includes HasTasks:
#
#   Task.ask "Retorna 3.000 ¥ a Square", kind: "square_refund", about: refund
#
# Discord shows the name, so it says nothing about who a person is. While one of a kind is not done, the
# same record gets no second one. The record hears of it in task_done(task).
class Task < ApplicationRecord
  include ForMembers

  has_settings :name, :due_on, :responsible_id, :second_responsible_id, :role, :details

  belongs_to :subject, polymorphic: true, optional: true
  belongs_to :done_by, class_name: "Member", optional: true
  has_many :board_notices, as: :subject, dependent: :delete_all

  validates :due_on, presence: true
  # A year that is typed wrong.
  validate -> { errors.add :due_on, :invalid }, if: -> { days_before && days_before.abs > CountedDays::MOST }

  before_validation -> { self.test_data = subject.test_data }, on: :create, if: -> { subject&.has_attribute?(:test_data) }
  # The day moves with that of the activity from then on.
  before_validation -> { self.days_before = (subject.starts_at.to_date - due_on).to_i }, if: -> { due_on_changed? && due_on && !asked_by_application? && activity&.dated? }
  before_save -> { self.told_at = nil }, if: :due_on_changed?

  scope :undone, -> { where(done_at: nil) }
  scope :done, -> { where.not(done_at: nil) }
  # Nobody prepares an activity that was cancelled.
  scope :waiting, -> { undone.merge(where(subject_type: nil).or(where.not(subject_type: "Activity")).or(where(subject_id: Activity.not_cancelled.select(:id)))) }
  # Those that the board has to be told about, which tell does.
  scope :due_and_untold, -> { waiting.where(due_on: ..Date.current, told_at: nil) }
  scope :first_due_first, -> { order(:due_on, :id) }

  def self.ask(name, kind:, about:, due_on: Date.current, **)
    about.tasks.undone.create_with(name:, due_on:, **).create_or_find_by!(kind:)
  end

  def activity = (subject if subject.is_a?(Activity))

  def done? = done_at.present?
  def late? = !done? && due_on.past?
  def asked_by_application? = kind.present?

  # Says whether it is done, also when somebody else did it first.
  def finish(by:)
    with_lock do
      next true if done?

      update! done_at: Time.current, done_by: by
      subject&.task_done self
      true
    end
  end

  # False when it cannot go back, also because it was asked for again since.
  def take_back
    with_lock do
      next true unless done?
      next false if asked_by_application? && subject.tasks.undone.exists?(kind:)
      next false if subject && !subject.task_taken_back(self)

      update! done_at: nil, done_by: nil
      follow_activity if days_before
      true
    end
  end

  # For one that nobody has yet. False when somebody was faster.
  def give_to(member) = with_lock { nobody? && update!(responsible: member) }

  # Once for each day that it is for.
  def tell
    with_lock do
      next unless self.class.due_and_untold.exists?(id)

      update! told_at: Time.current
      board_notices.create! kind: "task_due"
    end
  end

  def follow_activity = update!(due_on: activity.day_before(days_before))

  # Into the same activity on another day, or into its manual. A task of the manual is taken from there. What
  # the application asked for was for this activity alone.
  def copy_to(owner, **)
    return if asked_by_application? || owner.has?(self)
    return owner.manual_tasks.create!(**work, days_before:).tap { update! manual_task_id: it.id } if owner.is_a?(Manual)

    owner.tasks.create!(**work, manual_task_id:, due_on: owner.day_before(days_before))
  end
end
