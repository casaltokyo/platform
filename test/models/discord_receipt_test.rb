require "test_helper"
require "support/sample_expenses"

class DiscordReceiptTest < ActiveSupport::TestCase
  include SampleExpenses

  DISCORD = Fake::DiscordGateway
  PHOTO = "https://cdn.discordapp.com/ephemeral-attachments/1/2/rebut.jpg?ex=1"

  setup do
    @photo = File.binread(draw(60, 40))
    DISCORD.files = {PHOTO => @photo}
  end

  test "a file that is no receipt is told, begins nothing, and can be sent again" do
    DISCORD.files = {PHOTO => "hola"}
    receipt = carried_out
    assert_equal ["done", nil], receipt.values_at(:state, :expense)
    assert_match(/\A«rebut.jpg» no s'ha pogut desar\. /, said)
    assert_not Expense.exists?(state: "draft")

    DISCORD.files = {PHOTO => @photo}
    assert_equal receipt, carried_out
    assert_predicate receipt.reload.expense, :draft?
    assert_nil take
  end

  test "a file that Discord does not give any more is told too, without an incident" do
    DISCORD.files = {}
    assert_equal "done", carried_out.state
    assert_match(/no s'ha pogut desar/, said)
    assert_empty Incident.all
  end

  test "when nobody can be told any more that a file was lost, the board gets an incident" do
    DISCORD.fail_with ApplicationGateway::Unavailable.new("cdn.discordapp.com: 503")
    receipt = carried_out
    assert_equal "pending", receipt.state

    DISCORD.fail_with nil
    DISCORD.files = {}
    travel 16.minutes
    receipt.carry_out
    assert_equal ["failed", "discord_receipt"], [receipt.state, Incident.sole.kind]
    assert_empty DISCORD.replies

    assert_equal receipt, take(url: PHOTO)
  end

  test "an answer that does not arrive leaves the expense, and one alone" do
    failing = ApplicationGateway::Unavailable.new("discord.com: 503")
    reply_with(-> { raise failing }) { assert_equal "pending", carried_out.state }
    receipt = DiscordReceipt.sole
    assert receipt.expense

    travel 1.minute
    assert_no_difference(-> { Expense.count }) { receipt.carry_out }
    assert_equal ["done", 1], [receipt.state, DISCORD.replies.size]
  end

  test "Discord that refuses the answer is no failure, because the expense is there" do
    reply_with(-> { raise ApplicationGateway::Refused, "discord.com: 401" }) { assert_equal "done", carried_out.state }
    assert DiscordReceipt.sole.expense
    assert_empty Incident.all
  end

  test "one that is on its way is not taken twice" do
    receipt = take
    assert_nil take
    assert receipt.claim
    assert_nil take
    assert_predicate receipt.reload, :in_progress?
  end

  test "an expense is not kept when what goes with it cannot be saved" do
    assert_no_difference -> { Expense.count } do
      assert_raises(RuntimeError) { Expense.begin_with(receipt(60, 40), by: members(:anna)) { raise "x" } }
    end
  end

  test "an expense that was deleted can be sent again" do
    receipt = carried_out
    receipt.expense.destroy!
    assert_equal receipt, take
  end

  private

  def take(url: PHOTO) = DiscordReceipt.take({"id" => "7", "filename" => "rebut.jpg", "url" => url}, member: members(:anna), reply_token: "a-token")

  def carried_out
    clear_enqueued_jobs
    take.tap { perform_enqueued_jobs only: CarryOutJob, except: nil }.reload
  end

  def said = DISCORD.replies.last[:content]

  def reply_with(answer)
    before = DISCORD.instance_method(:reply)
    DISCORD.define_method(:reply) { |*, **| answer.call }
    yield
  ensure
    DISCORD.define_method :reply, before
  end
end
