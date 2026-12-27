require "test_helper"
require "support/sample_conversations"

class ConversationTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleConversations

  setup do
    Conversation.destroy_all
    ActionMailer::Base.deliveries.clear
    @anna, @bernat = members(:anna, :bernat)
    travel_to Time.zone.parse("2027-01-15 10:00")
    @conversation = conversation
  end

  test "a new one waits, is nobody's, and tells the board without a word of it" do
    assert @conversation.waiting?
    assert_nil @conversation.responsible
    assert_equal Time.zone.parse("2027-01-20 10:00"), @conversation.late_from
    assert_equal [["message", @conversation]], BoardNotice.all.map { [it.kind, it.subject] }
    assert_equal %w[created_at id kind subject_id subject_type updated_at], BoardNotice.column_names.sort
  end

  test "it is late after three working days, and not when it was answered" do
    travel_to Time.zone.parse("2027-01-20 09:59")
    assert_not @conversation.late?
    travel_to Time.zone.parse("2027-01-20 10:01")
    assert @conversation.late?

    answer "Diumenge."
    assert_not @conversation.late?
  end

  test "whoever answers one of nobody becomes its responsible, and one of somebody stays with that person" do
    answer "Diumenge."
    assert_equal [true, @anna, @anna], [@conversation.answered?, @conversation.member, @conversation.settled_by]

    @conversation.assign @bernat
    @conversation.receive "Gràcies! I a quina hora?"
    assert_equal [true, @bernat], [@conversation.waiting?, @conversation.responsible]
    answer "A les onze."
    assert_equal [@bernat, @anna], [@conversation.responsible, @conversation.settled_by]
  end

  test "one of a member who left is nobody's" do
    @conversation.assign @bernat
    @bernat.remove by: @anna
    assert_nil @conversation.reload.responsible

    answer "Diumenge."
    assert_equal @anna, @conversation.responsible
  end

  test "another message while it waits does not begin the count again, nor tell the board twice" do
    travel 1.day
    @conversation.receive "Hola?"
    assert_equal Time.zone.parse("2027-01-20 10:00"), @conversation.late_from
    assert_equal 1, BoardNotice.count
  end

  test "an empty answer and one that is too long are refused" do
    ["", " \n", "a" * (Message::LONGEST_ANSWER + 1)].each { assert_not answer(it) }
    assert @conversation.reload.waiting?
    assert_equal 1, @conversation.messages.count
    assert_no_enqueued_jobs only: CarryOutJob
  end

  test "two members who had the same page open do not both answer" do
    seen = @conversation.mark
    assert @conversation.answer("Diumenge.", by: @anna, seen:)

    other = Conversation.find(@conversation.id)
    assert_raises(Conversation::Conflict) { other.answer "Dissabte.", by: @bernat, seen: }
    assert_raises(Conversation::Conflict) { other.settle "no_answer", by: @bernat, seen: }
    assert_equal 2, other.messages.count
  end

  test "a message that came meanwhile stops the answer too" do
    seen = @conversation.mark
    @conversation.receive "Ja ho he trobat, gràcies!"
    assert_raises(Conversation::Conflict) { @conversation.answer "Diumenge.", by: @anna, seen: }
  end

  test "it is closed without an answer and opened again" do
    @conversation.settle "no_answer", by: @anna, seen: @conversation.mark
    assert_equal ["no_answer", @anna, Time.current], [@conversation.state, @conversation.settled_by, @conversation.settled_at]

    travel_to Time.zone.parse("2027-01-26 10:00")
    @conversation.reopen
    assert_equal ["waiting", nil, Time.zone.parse("2027-01-29 10:00")], [@conversation.state, @conversation.settled_by, @conversation.late_from]
  end

  test "an answer leaves as info@ to whoever wrote, with their message below, in their language" do
    @conversation.update! language: "ja"
    perform_enqueued_jobs { answer "Diumenge.\r\n\r\nAnna" }

    mail = ActionMailer::Base.deliveries.last
    answer = @conversation.messages.last
    assert_equal [["info@casal.tokyo"], ["merce@example.com"]], [mail.from, mail.to]
    assert_equal "#{answer.id}@casal.tokyo", mail.message_id
    assert_equal "お問い合わせへの返信（カザル・東京カタルーニャ会）", mail.subject
    assert_equal "text/plain", mail.mime_type
    assert_equal "Diumenge.\n\nAnna\n\n2027年1月15日 10:00 にいただいたメッセージ：\n\n> Bon dia! Quan és la calçotada?", mail.body.decoded.gsub("\r\n", "\n").strip
    assert answer.dispatch.done?
  end

  test "an answer that cannot leave makes the conversation wait again, as late as it was, until it leaves" do
    travel 1.day
    Fake::PostmarkGateway.fail_with ApplicationGateway::Refused.new("Postmark: 406")
    perform_enqueued_jobs { answer "Diumenge." }

    @conversation.reload
    assert_equal ["waiting", Time.zone.parse("2027-01-20 10:00"), @anna], [@conversation.state, @conversation.late_from, @conversation.responsible]
    assert_equal "Una resposta de la bústia", Incident.unsolved.sole.label

    Fake::PostmarkGateway.fail_with nil
    perform_enqueued_jobs { Incident.unsolved.sole.try_again }
    assert @conversation.reload.answered?
    assert_equal 1, ActionMailer::Base.deliveries.size
    assert_empty Incident.unsolved
  end

  test "an answer that fails after another one has left changes nothing" do
    answer "Diumenge."
    first = @conversation.messages.last
    answer "Perdó, dissabte."
    @conversation.answer_lost first
    assert @conversation.reload.answered?
  end

  test "while the part is off no answer leaves" do
    parts(:inbox).switch_off
    perform_enqueued_jobs { answer "Diumenge." }
    assert_empty ActionMailer::Base.deliveries
    assert @conversation.reload.waiting?
  end

  test "names and texts are encrypted" do
    assert_equal %i[name subject], Conversation.encrypted_attributes.sort
    assert_equal %i[body], Message.encrypted_attributes.to_a
    assert_equal %i[body name], ContactMessage.encrypted_attributes.sort
    [Conversation, Message, ContactMessage].each { assert_includes it, Sensitive }
  end

  test "it goes three years after its last message, with everything" do
    answer "Diumenge."
    travel_to 3.years.from_now - 1.day
    RetentionJob.perform_now
    assert Conversation.exists?(@conversation.id)

    travel 2.days
    RetentionJob.perform_now
    assert_equal [0, 0, 0, 0], [Conversation, Message, Message::Dispatch, BoardNotice.where(kind: "message")].map(&:count)
  end

  test "it goes with its contact, and moves when two contacts are joined" do
    Contact::Merge.new(contacts(:jordi), contacts(:merce)).call
    assert_equal contacts(:jordi), @conversation.reload.contact

    contacts(:jordi).reload.destroy!
    assert_not Conversation.exists?(@conversation.id)
  end

  private

  def answer(text) = @conversation.answer(text, by: @anna, seen: @conversation.mark)
end
