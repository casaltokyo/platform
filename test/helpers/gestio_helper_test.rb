require "test_helper"

class GestioHelperTest < ActionView::TestCase
  test "a group with one entry shows as that entry on the start page" do
    members = WorkspaceMenu::Group.new(name: "people", entries: [WorkspaceMenu::Entry.new(name: "members", route: "gestio_members_path")])
    view.define_singleton_method(:workspace_menu) { [members] }
    render template: "gestio/home/show"

    assert_select "h2", 1
    assert_select "h2 a[href='#{gestio_members_path}']", "Membres"
  end
end
