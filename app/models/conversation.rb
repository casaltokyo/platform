# What somebody from outside and the Casal write to each other about one thing. While it waits, the Casal owes
# an answer, and member is who has to give it.
#
#   conversation.answer("Bon dia!", by: Current.member, seen: conversation.mark)
#
# answer and settle raise Conflict when it is no longer as the person had read it.
class Conversation < ApplicationRecord
  include Sensitive

  class Conflict < StandardError
    def initialize = super("The conversation has changed since it was opened")
  end

  # From the last message.
  KEPT_FOR = 3.years
  # In working days.
  LATE_AFTER = 3

  belongs_to :contact, optional: true
  belongs_to :member, optional: true
  belongs_to :settled_by, class_name: "Member", optional: true
  has_many :messages, -> { order(:id) }, dependent: :destroy, inverse_of: :conversation
  has_many :board_notices, as: :subject, dependent: :delete_all

  # no_answer is for what needs none, such as an advertisement.
  WAYS_TO_SETTLE = %w[answered no_answer]

  enum :state, ["waiting", *WAYS_TO_SETTLE].index_by(&:itself), validate: true, scopes: false

  encrypts :name, :subject

  scope :waiting, -> { where(state: "waiting").order(:late_from, :id) }
  scope :settled, -> { where.not(state: "waiting").order(last_message_at: :desc, id: :desc) }
  scope :for_list, -> { includes(:member, :messages) }
  scope :for_page, -> { includes(messages: [:member, dispatch: :incidents]) }

  class << self
    def begin_with(text, **)
      transaction { create!(last_message_at: Time.current, **).tap { it.receive text } }
    end

    def forget_old = where(last_message_at: ...KEPT_FOR.ago).find_each(&:destroy!)
  end

  def receive(text)
    with_lock do
      messages.create!(kind: "received", body: text)
      wait unless waiting? && late_from
      update! last_message_at: Time.current
    end
  end

  # False when the text is empty or too long.
  def answer(text, by:, seen:)
    change seen do
      message = messages.build(kind: "answer", body: text, member: by)
      next false unless message.save

      message.create_dispatch!
      update! last_message_at: Time.current
      settled "answered", by:, at: message.created_at
    end
  end

  # For what was answered somewhere else, or needs no answer.
  def settle(as, by:, seen:) = change(seen) { settled as, by: }

  def reopen = with_lock { wait unless waiting? }

  # The person has no answer after all. How late it is counts from the message, not from now. False when this
  # answer is not what the person waits for: something was written since, or a member closed it in another way.
  def answer_lost(message)
    with_lock do
      next false if messages.last != message || (settled_at && !settled_by_answer?)

      update! state: "waiting"
    end
  end

  def answer_sent_again(message)
    with_lock { settled "answered", by: message.member, at: message.created_at if waiting? && messages.last == message }
  end

  def assign(member) = update!(member:)

  # From the messages that are loaded, if they are: those are the ones that the page shows.
  def mark = [messages.last&.id, state, settled_at&.to_f].join(" ")

  # An answer closes it at its own time, and a member who marks it does so later.
  def settled_by_answer? = messages.last.answer? && settled_at == messages.last.created_at

  def late? = waiting? && late_from.past?

  # Whoever has left the board answers nothing.
  def responsible = (member unless member&.removed_at)

  def writer = name || email_address

  def label = subject || messages.first.body.squish.truncate(80)

  private

  def change(seen)
    with_lock do
      raise Conflict unless mark == seen

      yield
    end
  end

  def settled(state, by:, at: Time.current)
    messages.answer.includes(:dispatch).map(&:dispatch).select(&:failed?).each(&:give_up)
    update! state:, settled_by: by, settled_at: at, member: responsible || by
  end

  def wait
    update! state: "waiting", late_from: WorkingTime.after(Time.current, LATE_AFTER), settled_by: nil, settled_at: nil
    board_notices.create! kind: "message"
  end
end
