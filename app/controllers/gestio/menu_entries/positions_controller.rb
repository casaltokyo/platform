class Gestio::MenuEntries::PositionsController < Gestio::BaseController
  def update
    MenuEntry.find(params[:menu_entry_id]).move(params.expect(:direction))
    redirect_to gestio_menu_entries_path, status: :see_other
  end
end
