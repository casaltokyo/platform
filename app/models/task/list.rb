# Tasks in the order in which somebody looks at them.
class Task::List
  SOON = 7.days

  attr_reader :late, :soon, :later

  def initialize(tasks)
    today = Date.current
    @late, others = tasks.sort_by { [it.due_on, it.id] }.partition { it.due_on < today }
    @soon, @later = others.partition { it.due_on <= today + SOON }
  end

  def groups = {late:, soon:, later:}.reject { |_, tasks| tasks.empty? }
end
