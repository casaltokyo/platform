module GestioHelper
  # Each part adds its own entry as a partial in this folder.
  def menu_entries
    Rails.root.glob("app/views/gestio/menu/_*.html.erb").map { it.basename(".html.erb").to_s.delete_prefix "_" }.sort
  end
end
