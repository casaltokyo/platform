# How an activity of every year is prepared: what to do and how many days before, the budget, what to buy and
# where, and the mails.
class Manual < ApplicationRecord
  include Planned

  has_settings :notes

  belongs_to :series
  has_many :manual_tasks, -> { in_order }, dependent: :destroy, inverse_of: :manual
  has_many :sources, class_name: "ManualSource", dependent: :destroy, inverse_of: :manual
  has_many :mail_texts, -> { in_order }, dependent: :destroy, inverse_of: :manual

  before_validation -> { self.test_data = series.test_data }, on: :create, if: :series
  # A manual that is written again can take them again.
  before_destroy -> { Task.where(manual_task_id: manual_task_ids).update_all(manual_task_id: nil) }, prepend: true

  normalizes :notes, with: -> { it.strip.presence }

  validates :notes, length: {maximum: 20_000}

  delegate :name, to: :series

  # A new one begins with what that activity had.
  def self.of(series, from: series.last_activity)
    transaction do
      create_or_find_by!(series:).tap { |manual| manual.take manual.lacking(from) if from && manual.previously_new_record? }
    end
  end

  def pieces = [*manual_tasks, *super]

  # A task of an activity is here when it came from here, or when it is the same by its name and its day.
  def has?(piece)
    return super unless piece.is_a?(Task)

    manual_tasks.any? { it.id == piece.manual_task_id || it.same_work?(piece) }
  end
end
