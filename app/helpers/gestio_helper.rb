module GestioHelper
  BUTTON = "cursor-pointer rounded border border-gray-400 px-4 py-2 hover:bg-gray-100"
  FIELD = "w-full rounded border border-gray-500 bg-white px-3 py-2"

  def gestio_button_to(label, url, **) = button_to(label, url, class: BUTTON, **)

  def menu_entries
    Rails.root.glob("app/views/gestio/menu/_*.html.erb").map { it.basename(".html.erb").to_s.delete_prefix "_" }.sort
  end
end
