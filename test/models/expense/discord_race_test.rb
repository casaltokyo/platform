require "test_helper"
require "support/at_once"
require "support/sample_expenses"

# Two members who press a button of the same notice together, with real transactions on two connections to the
# database file.
class Expense::DiscordRaceTest < ActiveSupport::TestCase
  include AtOnce
  include SampleExpenses

  # Both have then found the expense waiting before either of them decides.
  module SlowFind
    def find_by(...) = super.tap { sleep 0.02 if Thread.current[:slow_find] }
  end
  Expense.singleton_class.prepend SlowFind

  self.use_transactional_tests = false

  setup do
    DiscordAccount.link members(:anna), outside_id: "1", name: "anna"
    DiscordAccount.link members(:bernat), outside_id: "2", name: "bernat"
  end

  teardown do
    Expense.where(supplier: "Botiga de prova").destroy_all
    [DiscordAccount, BoardNotice].each(&:delete_all)
  end

  test "of two members who approve at the same moment one does it, and the other reads who did" do
    5.times do
      expense = sent
      answers = press_at_once(expense, "approve", "approve")
      done, late = answers.partition { it[:type] == DiscordInteraction::CHANGE }

      assert_equal [1, 1], [done.size, late.size]
      expense = Expense.find(expense.id)
      assert_predicate expense, :approved?
      assert_equal members(:anna, :bernat)[answers.index(done.sole)], expense.decided_by
      assert_equal "#{expense.decided_by.name} ja l'ha aprovada.", late.sole[:data][:content]
      assert_equal expense, expense.reimbursement.expenses.sole
      expense.destroy!
    end
  end

  test "of one who approves and one who refuses at the same moment only one decides" do
    5.times do
      expense = sent
      answers = press_at_once(expense, "approve", "refuse")

      assert_equal 1, answers.count { it[:type] == DiscordInteraction::CHANGE }
      decided = answers.index { it[:type] == DiscordInteraction::CHANGE }
      expense = Expense.find(expense.id)
      assert_equal [%w[approved refused][decided], members(:anna, :bernat)[decided]], [expense.state, expense.decided_by]
      expense.destroy!
    end
  end

  private

  def press_at_once(expense, *actions)
    pressed = actions.each_with_index.map { |action, number| press(action, expense, by: (number + 1).to_s) }
    at_once do |number|
      Thread.current[:slow_find] = true
      DiscordInteraction.new(pressed[number]).answer
    end
  end

  def press(action, expense, by:)
    said = {"custom_id" => "#{action}:#{expense.id}:#{expense.version}"}
    said["components"] = [{"component" => {"value" => "Falta el tiquet"}}] if action == "refuse"
    {"type" => (action == "refuse") ? DiscordInteraction::FORM : DiscordInteraction::BUTTON, "member" => {"user" => {"id" => by, "username" => "x"}}, "message" => {"content" => "L'avís"}, "data" => said}
  end
end
