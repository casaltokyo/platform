# The pack of lessons of one pupil. It is
#
#   offered    since a member made it, until it is paid
#   paid       each lesson that is given is marked, until none is left or it expires
#   stopped    when it ended before its lessons did, and what goes back was decided
#   cancelled  when a member took the offer back, or the pupil was deleted
#
# A lesson that was called off is not marked, so it uses none. What is left is counted each time.
#
# One that was paid before this platform is paid from the beginning, without a payment. given_before says how many of its
# lessons had been given by then.
class LessonPack < ApplicationRecord
  include Importable
  include Sensitive
  include Payable
  include Stopping

  TIME_TO_PAY = 30.minutes
  # The pupil can look at what was given for some time after it ended.
  LINK_LASTS = 30.days
  LINK_TASK = "lessons"

  # Only members read these.
  def self.refusal(reason) = ->(*) { I18n.t(reason, scope: "gestio.lesson_packs.refusals", locale: :ca) }

  has_settings :expires_on, :teacher_id

  belongs_to :contact, optional: true
  belongs_to :teacher, class_name: "Contact", optional: true, inverse_of: :taught_packs
  # What its money is income of, from the day it is paid.
  belongs_to :activity, optional: true
  belongs_to :offered_by, class_name: "Member", optional: true
  belongs_to :cancelled_by, class_name: "Member", optional: true
  has_many :lessons, -> { order(:given_on, :id) }, dependent: :destroy, inverse_of: :lesson_pack
  has_many :messages, class_name: "LessonPack::Message", dependent: :destroy, inverse_of: :lesson_pack

  enum :state, %w[offered paid stopped cancelled].index_by(&:itself), default: "offered"

  delegate :email_address, :name, to: :contact, allow_nil: true

  validates :language, inclusion: Edition::LANGUAGES
  validates :lesson_count, :price, numericality: {only_integer: true, greater_than: 0}
  validates :given_before, numericality: {only_integer: true, greater_than_or_equal_to: 0, less_than_or_equal_to: :lesson_count}, if: :lesson_count
  validates :expires_on, presence: true
  validates :expires_on, comparison: {greater_than: -> { Date.current }, message: refusal(:already_over)}, on: :create, if: :expires_on
  # The pupil has read the date, and has perhaps paid.
  validates :expires_on, comparison: {greater_than: :expires_on_in_database, message: refusal(:only_later)}, on: :update, if: -> { expires_on && expires_on_changed? }
  validate -> { errors.add :base, :long_contract, message: LongContract.refusal }, if: -> { expires_on && price && expires_on_changed? && (persisted? || offered?) && LongContract.between?(offered_on, expires_on, price:) }
  validate -> { errors.add :contact_id, :no_address, message: self.class.refusal(:no_address) if email_address.nil? }, on: :create
  validate -> { errors.add :teacher_id, :no_teacher, message: self.class.refusal(:no_teacher) unless teacher&.teacher? }, on: :create
  # The mail with the link leaves at once.
  validate -> { errors.add :base, :not_ready if self.class.missing.any? }, on: :create, if: :offered?

  after_create -> { messages.create! kind: "offer" }, if: :offered?

  scope :going_on, -> { paid.where(expires_on: Date.current..) }
  # What the teacher sees: also those that have just ended, to know why no lesson can be marked.
  scope :to_teach, -> { paid.where(expires_on: LINK_LASTS.ago.to_date..) }
  scope :to_be_paid, -> { offered.where(expires_on: Date.current..) }
  scope :over, -> { cancelled.or(stopped).or(where(expires_on: ...Date.current)) }
  scope :newest_first, -> { order(created_at: :desc, id: :desc) }

  class << self
    # From the day when it expired, or ended before.
    def forget_old
      time = Retention::PARTICIPATION.ago
      ended = where(stopped_at: ..time).or(where(cancelled_at: ..time)).or(where(expires_on: ...time.to_date))
      settled.and(ended).and(where.not(contact_id: nil).or(where.not(note: nil))).find_each.count { it.forget_person || true }
    end

    def of(pack_offer, **attributes)
      new(**pack_offer.slice(:name_ca, :name_ja, :lesson_count, :price), expires_on: pack_offer.expires_on, **attributes).tap do |pack|
        pack.test_data = pack_offer.test_data || pack.contact&.test_data || false unless attributes.key?(:test_data)
      end
    end

    def teacher_links_end_at = 6.months.from_now.end_of_day
    def links_of(teacher) = teacher.links_to_tasks.usable.where(task: LINK_TASK).includes(:added_by).order(:id)

    # What the board has to do before a pack can be paid: a way to pay, and texts to publish.
    def missing
      [*(:way_to_pay if Payment.kinds_on.none?), *%i[privacy data_abroad confirmation_by_email contact_phone issuer].reject { LegalText.published? it }]
    end
  end

  def link_over? = expires_on < LINK_LASTS.ago.to_date

  def title(locale = I18n.locale) = {ca: name_ca, ja: name_ja}.fetch(locale.to_sym)
  def name_for_board = name_ca
  def offered_on = (created_at || Time.current).to_date

  # By the date that is saved: a form that was refused holds another one.
  def expired? = expires_on_in_database < Date.current
  def left = lesson_count - given_before - lessons.size
  def paid_before_platform? = paid_already? && payments.none?

  def total = price
  def paid_already? = paid_at.present?
  def open_to_pay? = offered? && !expired?
  def stage = (offered? && expired?) ? "over" : state
  def late = (:too_late unless open_to_pay?)
  def online? = Payment.kinds_for(price).any?
  def obstacle = (:not_ready if self.class.missing.any?)
  def mail_question = (Consent.question(:confirmation_by_email) unless agreed_at)
  def payment_ends_at = [TIME_TO_PAY.from_now, expires_on.end_of_day].min

  # What the box of its page accepts. reader is the contact who is signed in, or nil.
  def questions(reader) = agreed_at ? [] : Consent.missing(:data_abroad, :confirmation_by_email, contact: (reader if reader == contact))

  # What comes next is the page to pay. seen is the total that the pupil read.
  def go_to_pay(seen:, consent:, reader: nil)
    change do
      next refuse(late) if late
      next refuse(:other_total) unless seen.to_i == total
      next refuse(obstacle) if obstacle
      next refuse(:way_to_pay) unless online?
      next true if agreed_at
      # Whoever has the link is not always the person it was sent to.
      next refuse(:not_accepted) unless Consent.give(contact, questions(reader), answer: consent, form: "lesson_pack", proven: reader == contact)

      update! agreed_at: Time.current
    end
  end

  def paid(payment)
    change do
      if payment.amount == total && open_to_pay?
        update! state: "paid", paid_at: payment.received_at, activity: GrantYear.standing_at(payment.received_at, "adult_classes")
        messages.create!(kind: "confirmation", payment:)
      else
        # What Stripe keeps of it is a cost of the classes.
        update! activity: GrantYear.standing_at(payment.received_at, "adult_classes") unless activity
        send_back payment, "not_expected"
      end
    end
  end

  # Nobody else waits for a pack, so the pupil can simply try again.
  def payment_cancelled(_payment) = true

  # Money that is on its way when the offer is taken back returns by itself.
  def cancel(by:)
    change do
      next refuse(:changed_meanwhile) unless offered?

      end_payments
      update! state: "cancelled", cancelled_at: Time.current, cancelled_by: by
    end
  end

  # seen is how many were left when the page was opened, so a button that is pressed twice marks one. With link, the
  # teacher marks it, and otherwise a member.
  def mark_lesson(given_on:, seen:, by: nil, link: nil)
    change do
      next refuse(:changed_meanwhile) if stopped?
      next refuse(:not_paid) unless paid?
      next refuse(:expired, day: I18n.l(expires_on, format: :long)) if expired?
      next refuse(:changed_meanwhile) unless seen.to_i == left
      next refuse(:none_left) if left.zero?

      lesson = lessons.new(given_on:, marked_by: by, personal_link: link)
      next true if lesson.save

      lessons.reset
      refuse :wrong_day
    end
  end

  def undo_lesson(id, only_of_today: false)
    change do
      lesson = lessons.find { it.id == id }
      next refuse(:changed_meanwhile) unless paid? && lesson
      next refuse(:only_same_day) if only_of_today && !lesson.marked_today?

      lessons.destroy lesson
    end
  end

  # The person was deleted, or it is long ago. What was paid and given stays.
  def forget_person
    transaction do
      cancel by: nil if offered?
      remember_payer
      update_columns contact_id: nil, note: nil
      forget_words_of_payments
    end
  end
end
