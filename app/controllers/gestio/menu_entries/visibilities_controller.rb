class Gestio::MenuEntries::VisibilitiesController < Gestio::BaseController
  def create = change(hidden_at: nil)
  def destroy = change(hidden_at: Time.current)

  private

  def change(**attributes)
    MenuEntry.find(params[:menu_entry_id]).update!(attributes)
    redirect_to gestio_menu_entries_path, status: :see_other
  end
end
