# What somebody from outside and the Casal write to each other about one thing. While it waits, the Casal owes
# an answer, and member is who has to give it.
#
#   conversation.answer("Bon dia!", by: Current.member, seen: conversation.mark)
#
# answer and settle raise Conflict when it is no longer as the person had read it.
class Conversation < ApplicationRecord
  include Importable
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
  # One that was approved is ours by now, and stays on the page without what was written about it.
  has_one :announcement, dependent: :nullify

  # no_answer is for what needs none, such as an advertisement.
  WAYS_TO_SETTLE = %w[answered no_answer]

  enum :state, ["waiting", *WAYS_TO_SETTLE].index_by(&:itself), validate: true, scopes: false

  encrypts :name, :subject

  before_destroy -> { announcement.destroy! if announcement&.editions&.published&.none? }, prepend: true

  scope :waiting, -> { where(state: "waiting").order(:late_from, :id) }
  scope :settled, -> { where.not(state: "waiting").order(last_message_at: :desc, id: :desc) }
  scope :late, -> { where(state: "waiting", late_from: ..Time.current, reminded_at: nil) }
  scope :for_list, -> { includes(:member, messages: [:proposals, :dispatch, :files_attachments]) }
  scope :for_page, -> { includes(messages: [:member, :proposals, dispatch: :incidents, files_attachments: :blob]) }

  class << self
    def begin_with(text, message: {}, **)
      transaction { create!(last_message_at: Time.current, member: DutyTurn.member, **).tap { it.receive text, **message } }
    end

    # A mail that arrives twice is one message.
    def take_in(mail)
      return if mail.ours? || Message.exists?(mail_id: mail.id)

      transaction do
        conversation = answered_by(mail)
        # Of somebody on holidays, for example after an issue of the newsletter. Nobody has to answer it.
        next if mail.automatic_reply? && (conversation.nil? || mail.member)
        next conversation.take_in(mail) if conversation

        # No form sends a mail, so whoever writes one is real, also if they had tried the site.
        contact = Identity.find_by(email_address: mail.answer_to)&.contact&.kept_unless(false)
        begin_with mail.text, message: {files: mail.keep_files, mail_id: mail.id, email_address: mail.sender, name: mail.name},
          email_address: mail.answer_to, name: mail.name, subject: mail.subject, contact:, language: mail.language || contact&.language
      end
    end

    # Also those that arrived before the person was among the contacts.
    def of(contact) = where(contact:).or(where(contact: nil, email_address: contact.identities.map(&:email_address)))

    # With what they wrote in the conversations of others.
    def forget(contact)
      of(contact).find_each(&:destroy!)
      Message.where(email_address: contact.identities.map(&:email_address)).group_by(&:conversation).each do |conversation, written|
        written.include?(conversation.messages.first) ? conversation.destroy! : written.each(&:destroy!)
      end
    end

    def forget_old = where(last_message_at: ...KEPT_FOR.ago).find_each.count(&:destroy!)

    private

    # Some mail programs name no mail that we know, so the last one that we wrote to that address counts too.
    def answered_by(mail)
      return unless mail.reply?

      Message.of_mails(mail.references).last&.conversation ||
        Message.answer.joins(:conversation).where(conversations: {email_address: mail.answer_to}).order(:id).last&.conversation
    end
  end

  # waits is false for what needs no answer, such as the one that a mail program gives by itself.
  def receive(text, waits: true, email_address: nil, name: nil, **)
    author = {email_address:, name:} if email_address && email_address != self.email_address
    with_lock do
      message = messages.create!(kind: "received", body: text, **author.to_h, **)
      wait if waits && !(waiting? && late_from)
      update! last_message_at: Time.current
      ask_assistant_about message if waits
    end
  end

  # A mail that belongs here. What a member wrote to the person is an answer, and what a member wrote only to the
  # others is a note.
  def take_in(mail)
    # The person can be of the board too.
    member = mail.member unless mail.sender == email_address
    return mail.to?(email_address) ? answered_by_mail(mail, member) : note_from(mail, member) if member

    receive mail.text, waits: !mail.automatic_reply?, files: mail.keep_files, mail_id: mail.id, email_address: mail.sender, name: mail.name
  end

  # What the assistant says, while the person waits. Nil when the newest message is one that it did not read, such as
  # that of somebody else: what it said of an older one would hide it.
  def reading = (newest_received&.reading if waiting?)
  def being_read? = waiting? && newest_received&.being_read?

  def waits_for_reading_of?(message) = waiting? && newest_received == message

  # The assistant says so, and it saw all that came since our last answer: not what somebody else wrote, nor a
  # file, nor more than fits in what it gets. It can have taken an answer that never arrived for one that did.
  def seems_to_need_no_answer?
    return false unless reading&.needs_answer? == false

    since_answer = messages.reverse.take_while { !it.answer? || it.lost? }
    unanswered = since_answer.select(&:received?)
    since_answer.none?(&:lost?) && unanswered.size <= Message::MOST_IN_THREAD && unanswered.all? { it.email_address.in?(addresses_of_person) && it.seen_whole_by_assistant? }
  end

  # False when the text is empty or too long. reading is the one whose draft was in the form.
  def answer(text, by:, seen:, reading: nil)
    change seen do
      message = messages.build(kind: "answer", body: text, member: by)
      next false unless message.save

      message.create_dispatch!
      Proposal.to_decide.where(id: reading, record: messages.received.to_a).find_each { it.accept by: }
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
      next false unless message == (waiting? ? last_shared : closing_answer)

      update! state: "waiting"
    end
  end

  def answer_sent_again(message)
    with_lock { settled "answered", by: message.member, at: message.created_at if waiting? && last_shared == message }
  end

  # The board is told once each time that it waits for too long.
  def remind
    with_lock do
      next unless late? && reminded_at.nil?

      update! reminded_at: Time.current
      board_notices.create! kind: "late_message"
    end
  end

  # What the person can see of it: what they wrote, and what was answered to them. Somebody else in the thread may not
  # have written to them. A message without an address came from the one that gets the answers.
  def shared_messages
    messages.where(kind: "answer").or(messages.where(kind: "received", email_address: addresses_of_person))
  end

  # Nil stands for the one that gets the answers.
  def addresses_of_person = [messages.find(&:received?).email_address, nil]

  def assign(member) = update!(member:)

  # From the messages that are loaded, if they are: those are the ones that the page shows.
  def mark = [messages.last&.id, state, settled_at&.to_f].join(" ")

  # An answer closes it at its own time, and a member who marks it does so later.
  def settled_by_answer? = closing_answer.present?

  def late? = waiting? && late_from <= Time.current

  # Whoever has left the board answers nothing.
  def responsible = (member unless member&.removed_at)

  def writer = name || email_address

  def label = subject || messages.first.body.squish.truncate(80).presence || I18n.t("gestio.conversations.no_text", locale: :ca)

  private

  def closing_answer = messages.select(&:answer?).rfind { it.created_at == settled_at }

  # A note among the members changes nothing for the person.
  def last_shared = messages.reject(&:note?).last

  def newest_received = messages.to_a.rfind(&:received?)

  def ask_assistant_about(message)
    leave_readings by: nil
    return unless message.email_address.in?(addresses_of_person) && message.new_text.present? && OpenRouterGateway.ready?(part: :inbox)

    # Read again: one that has files cannot be locked in the transaction that brings them.
    Message.find(message.id).propose :message_reading
  end

  def leave_readings(by:)
    received = messages.received.to_a
    Proposal.to_decide.where(record: received).find_each { it.discard by: }
    Incident.unsolved.where(record: Proposal.failed.where(record: received)).find_each(&:close)
  end

  def change(seen)
    with_lock do
      raise Conflict unless mark == seen

      yield
    end
  end

  def note_from(mail, member)
    with_lock do
      messages.create!(kind: "note", body: mail.text, member:, mail_id: mail.id, files: mail.keep_files)
      update! last_message_at: Time.current
    end
  end

  # It leaves what the person wrote after it waiting. The date of a mail has no fractions of a second.
  def answered_by_mail(mail, member)
    with_lock do
      seen_all = messages.received.where(created_at: mail.sent_at + 1.second..).none?
      message = messages.create!(kind: "answer", body: mail.text, member:, mail_id: mail.id, files: mail.keep_files)
      update! last_message_at: Time.current
      settled "answered", by: member, at: message.created_at if seen_all
    end
  end

  def settled(state, by:, at: Time.current)
    messages.answer.includes(:dispatch).filter_map(&:dispatch).select(&:failed?).each(&:give_up)
    leave_readings(by:)
    update! state:, settled_by: by, settled_at: at, member: responsible || by
  end

  def wait
    update! state: "waiting", late_from: WorkingTime.after(Time.current, LATE_AFTER), settled_by: nil, settled_at: nil, reminded_at: nil
    board_notices.create! kind: "message"
  end
end
