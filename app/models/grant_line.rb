# The four lines of the grant. Each one is justified by itself, so every expense goes to one of them.
module GrantLine
  ALL = %w[L1 L2 L3 L4]

  OF_PURPOSES = {"running" => "L1", "adult_classes" => "L3"}

  # The usual one for what is spent on an activity. The treasurer can choose another.
  def self.of(activity)
    activity && (OF_PURPOSES[activity.purpose] || activity.kind.grant_line)
  end

  def self.name_of(line) = I18n.t(line, scope: "gestio.expenses.lines", locale: :ca)
end
