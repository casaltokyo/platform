# How an activity went, for the board: how many came, what the grant report will say of it, and what to change
# next time, which the manual of its series shows. It is not the text of its page.
class Recap < ApplicationRecord
  # What the report of the grant takes.
  REPORT_LENGTH = 400..3_000
  LONGEST_NEXT_TIME = 3_000

  TASK = "recap"
  DAYS_TO_WRITE = 7
  # An old activity that is imported asks for nothing.
  ASKED_WITHIN = 30.days

  # Only members read these.
  def self.refusal(reason) = ->(recap, _) { I18n.t(reason, scope: "gestio.recaps.refusals", locale: :ca, count: recap.report.to_s.length) }

  has_settings :adults, :minors, :infants, :report, :next_time

  belongs_to :activity
  belongs_to :post, optional: true

  # A browser sends two characters for the end of a line.
  normalizes :report, :next_time, with: -> { it.gsub("\r\n", "\n").strip.presence }

  before_validation -> { self.test_data = activity.test_data }, on: :create, if: :activity

  validates :adults, :minors, :infants, numericality: {only_integer: true, in: 0..10_000}
  validates :report, length: {in: REPORT_LENGTH, message: refusal(:report_length)}
  validates :next_time, length: {maximum: LONGEST_NEXT_TIME}
  validate -> { errors.add :base, :not_finished, message: self.class.refusal(:not_finished) }, on: :create, unless: -> { activity&.over? }

  scope :with_lesson, -> { where.not(next_time: nil).joins(:activity).includes(:activity).order("activities.starts_at DESC", id: :desc) }

  class << self
    # Of each activity that has just finished, once: a member who marks the task as done without writing
    # anything has decided that there is nothing to write.
    def ask_for_missing
      Activity.waiting_for_recap.find_each do |activity|
        activity.transaction do
          Task.ask I18n.t("gestio.recaps.task", locale: :ca, name: activity.name).truncate(PlanPiece::LONGEST_NAME), kind: TASK, about: activity,
            due_on: Date.current + DAYS_TO_WRITE, responsible: activity.current_responsible
        end
      end
    end

    # With those who had a place, for the member to correct.
    def begin_for(activity)
      came = Attendee.taking_places_in(activity).group(:category).count
      new(activity:, **(came.any? ? {adults: came["adult"].to_i, minors: came["minor"].to_i, infants: came["infant"].to_i} : {}))
    end
  end

  # The draft of a post that begins with the report, once.
  def begin_post(by:)
    with_lock do
      next post if post

      update! post: Post.create!(test_data:)
      post.save_draft "ca", seen: nil, by:, title: activity.name, blocks: [{kind: "text", body: report_in_html}]
      post.give_address
      post
    end
  end

  # The task ends with it, whoever writes it.
  def save_and_finish(attributes, read:, by:)
    transaction do
      saved = new_record? ? update(attributes) : save_settings(attributes, read:, by:)
      activity.tasks.undone.where(kind: TASK).find_each { it.finish by: } if saved
      saved
    end
  end

  private

  def report_in_html = report.split(/\n{2,}/).map { "<p>#{ERB::Util.h(it).gsub("\n", "<br>")}</p>" }.join
end
