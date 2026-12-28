# What everybody who comes to an activity is told by mail, whether or not they get the newsletter. The platform
# prepares a reminder and what a change or a cancellation makes necessary, a member writes a message, and none of
# them leaves before a member approves it. What it says of the activity is read from there until then, so another
# change is in it by itself. The words of a member are added to that. The families of the Patufets are told in the same
# way: see ToFamilies.
class GuestNotice < ApplicationRecord
  include HasSettings
  include HasTasks
  include Sending
  include ToFamilies

  TASK = "guest_notice"
  REMIND_BEFORE = 3
  LONGEST_BODY = 10_000

  has_settings :body_ca, :body_ja

  belongs_to :activity, optional: true, inverse_of: :guest_notices
  has_many :board_notices, as: :subject, dependent: :delete_all

  enum :kind, ["reminder", "change", "cancellation", "message", *KINDS].index_by(&:itself), validate: true

  normalizes :body_ca, :body_ja, with: -> { it.gsub("\r\n", "\n").strip.presence }

  validates :activity, presence: true, unless: :calendar?
  validates :body_ca, :body_ja, length: {maximum: LONGEST_BODY}
  validate -> { errors.add :base, :decided, message: I18n.t("gestio.guest_notices.refusals.decided", locale: :ca) }, on: :update, if: -> { (sent_at_in_database || dismissed_at_in_database) && (body_ca_changed? || body_ja_changed?) }
  validate -> { errors.add :base, :empty, message: I18n.t("gestio.guest_notices.refusals.empty", locale: :ca) }, if: -> { message? && bodies.empty? }

  before_validation -> { self.test_data = about.test_data }, on: :create

  scope :undecided, -> { where(sent_at: nil, dismissed_at: nil) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  class << self
    # By their booking. A change is for those who signed up before it, and a cancellation also for those who wait for a
    # place or were offered one, except the pupils of a course that was called off, who got their own mail.
    def recipients_of(activity, kind)
      all = activity.bookings
      case kind
      when "change" then all.confirmed.where(confirmed_at: ...activity.moved_at)
      when "cancellation"
        all.where(state: %w[confirmed waiting]).or(all.cancelled.where.not(offer_ends_at: nil).where(cancelled_at: activity.cancelled_at..))
          .where.not(id: Booking::Message.called_off.where(created_at: activity.cancelled_at..).select(:booking_id))
      else all.confirmed
      end
    end

    # Once for each activity that begins in the next days. One that was put off after its reminder gets another.
    def prepare_reminders
      Activity.where(starts_at: Time.current..REMIND_BEFORE.days.from_now.end_of_day).where.not(announced_at: nil).not_cancelled.where(id: Booking.confirmed.select(:activity_id)).find_each do |activity|
        # A course that can still be called off gets it on the first morning after its decision.
        next if activity.goes_ahead_state == :to_be_decided

        activity.with_lock { activity.prepare_notice "reminder" unless activity.guest_notices.reminder.exists?(created_at: activity.day_before(REMIND_BEFORE).beginning_of_day..) }
      end
    end

    # Nobody needs a reminder or the details of what has begun, or to hear what changed in what is over.
    def clear_away_late
      where(kind: %w[reminder details]).undecided.where(activity: Activity.where(starts_at: ..Time.current)).destroy_all
      change.undecided.where(activity: Activity.where(ends_at: ..Time.current)).destroy_all
    end
  end

  def bodies = {"ca" => body_ca, "ja" => body_ja}.compact
  def body(language = I18n.locale) = bodies[language.to_s]

  def decided? = sent? || dismissed?
  # What the board has to approve. A change of what is cancelled matters only if it is taken up again.
  def waiting? = !decided? && !(change? && activity.cancelled?)
  def dismissed? = dismissed_at.present?

  def before = Facts.from(facts_before)

  # signed_up_from leaves out those who already know: see follow_change.
  def recipients
    return Booking.none if to_families_alone?

    self.class.recipients_of(activity, kind).then { signed_up_from ? it.where(confirmed_at: signed_up_from..) : it }
  end

  # The activity changed once more before anybody was told, and before is what it was until now. When it is again what it
  # was at first, only those who signed up in between have something to hear, or the families if they were told then.
  def follow_change(before)
    if signed_up_from
      update! facts_before: before.to_column, signed_up_from: nil
    elsif self.before.same?(Facts.of(activity))
      heard_since?(created_at) ? update!(facts_before: before.to_column, signed_up_from: created_at) : destroy!
    end
  end

  def money_goes_back?(recipient) = recipient.is_a?(Booking) && ((change? && !recipient.free?) || (cancellation? && recipient.last_payment.present?))

  def ask_for_approval
    return unless waiting?

    task = Task.ask I18n.t(kind, scope: "gestio.guest_notices.tasks", locale: :ca, name: activity.name).truncate(PlanPiece::LONGEST_NAME), kind: TASK, about: self, responsible: activity.current_responsible
    # The board hears it once, and not again as a task that is due.
    task.update! told_at: Time.current
    board_notices.create! kind: "guest_notice"
    tell_board_the_day_before
  end

  # Again when the day has moved.
  def tell_board_the_day_before
    board_notices.pending.where(kind: "guest_notice_tomorrow").delete_all
    day_before = activity.starts_at - 1.day
    board_notices.create! kind: "guest_notice_tomorrow", due_at: day_before if waiting? && day_before.future?
  end

  def dismiss(by:)
    with_lock do
      next false if decided?

      task = tasks.undone.first
      task ? task.finish(by:) : update!(dismissed_at: Time.current)
    end
  end

  def task_done(task)
    update! dismissed_at: task.done_at unless decided?
  end

  def task_taken_back(_task)
    !sent? && about.guest_notices.undecided.where(kind:).none? && update!(dismissed_at: nil)
  end

  private

  def heard_since?(moment)
    recipients.exists?(confirmed_at: moment..) || self.class.families_hear?(activity, kind, from: moment)
  end
end
