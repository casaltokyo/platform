require "test_helper"
require "support/private_lists"

class PrivateMessagesTest < ActiveSupport::TestCase
  include PrivateLists

  test "one that nobody has opened waits for an answer, and nobody is told" do
    assert_nothing_leaves { import_private submissions: [old_message("m1", "Feu classes?", seen: false)] }

    conversation = there(:message, "m1")
    assert_equal ["waiting", nil, "Prova Missatge", "m1@example.com", ["Feu classes?"]], [conversation.state, conversation.member, conversation.name, conversation.email_address, conversation.messages.map(&:body)]
    assert_predicate conversation.late_from, :future?
    assert_empty conversation.board_notices
  end

  test "the others are closed, with their own date" do
    freeze_time
    counts = import_private contacts: [old_contact("ona")], submissions: [old_message("m1", email: "ona@example.com", at: 8.months.ago.iso8601)]

    conversation = there(:message, "m1")
    assert_equal ["no_answer", there(:contact, "ona"), 8.months.ago.change(usec: 0), nil], [conversation.state, conversation.contact, conversation.last_message_at, conversation.settled_by]
    assert_equal 1, counts[:messages_closed]
  end

  test "the form of the newsletter, one with birth dates and what is too old stay there" do
    submissions = [old_message("a", nil), old_message("b", birth_date_1: "2018-01-01"), old_message("c", at: 4.years.ago.iso8601)]
    counts = assert_no_difference(-> { Conversation.count }) { import_private(submissions:) }
    assert_equal [1, 1, 1], counts.values_at(:forms_out_without_message, :forms_out_personal, :messages_out_too_old)
  end

  test "one that was deleted here does not come back" do
    2.times { import_private submissions: [old_message("m1")] }
    there(:message, "m1").destroy!
    assert_equal 1, assert_no_difference(-> { Conversation.count }) { import_private submissions: [old_message("m1")] }[:messages_deleted_here]
  end

  test "one of somebody who was deleted here stays there" do
    contacts = [old_contact("ona")]
    import_private(contacts:)
    there(:contact, "ona").destroy!
    counts = assert_no_difference(-> { Conversation.count }) { import_private(contacts:, submissions: [old_message("m1", email: "ona@example.com")]) }
    assert_equal 1, counts[:messages_deleted_here]
  end

  test "a field that nobody knows stops, until the folder says what it is" do
    submissions = [old_message("m1", camp_9z: "Tardes")]
    assert_stops_privately(/\AThe forms have a field camp_9z/) { import_private(submissions:) }
    import_private(submissions:, files: {"form_fields.tsv" => "field\tmeaning\ncamp_9z\tnone\n"})
    assert_equal ["Bon dia"], there(:message, "m1").messages.map(&:body)
  end
end
