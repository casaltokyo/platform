# The menu of the workspace. Each part has a file in config/workspace_menu, which names a group, and under
# it each entry with the route it leads to.
class WorkspaceMenu
  GROUPS = %w[messages activities money people website settings]

  Entry = Data.define(:name, :route)

  Group = Data.define(:name, :entries) do
    # Then it shows without the name of its group.
    def only_entry = (entries.first if entries.one?)
  end

  def self.groups(files = Rails.root.glob("config/workspace_menu/*.yml"))
    entries = files.sort.map { YAML.load_file it }.each_with_object(GROUPS.index_with { [] }) do |part, groups|
      part.each { |group, routes| groups.fetch(group).concat routes.map { |name, route| Entry.new(name:, route:) } }
    end
    entries.filter_map { |name, list| Group.new(name:, entries: list) if list.any? }
  end
end
