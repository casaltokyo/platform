require "test_helper"

class WorkspaceMenuTest < ActiveSupport::TestCase
  test "the entries of several parts come together in their group, and the groups in their order" do
    groups = menu "a.yml" => {"settings" => {"parts" => "gestio_parts_path"}, "people" => {"members" => "gestio_members_path"}}, "b.yml" => {"people" => {"contacts" => "gestio_contacts_path"}}

    assert_equal [["people", %w[members contacts]], ["settings", %w[parts]]], groups.map { [it.name, it.entries.map(&:name)] }
    assert_equal [nil, "gestio_parts_path"], groups.map { it.only_entry&.route }
  end

  test "a group that does not exist is an error" do
    assert_raises(KeyError) { menu "a.yml" => {"website" => {}, "peple" => {"members" => "gestio_members_path"}} }
  end

  private

  def menu(files)
    Dir.mktmpdir do |folder|
      WorkspaceMenu.groups(files.map { |name, content| Pathname(folder).join(name).tap { it.write content.to_yaml } })
    end
  end
end
