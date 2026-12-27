class Gestio::MenuEntriesController < Gestio::BaseController
  before_action -> { @entry = MenuEntry.find(params[:id]) }, only: %i[edit update destroy]

  def index
    @entries = MenuEntry.at_the_top.in_order.includes(:entries).group_by(&:area)
  end

  def new
    @entry = MenuEntry.new(params.permit(:area, :parent_id))
  end

  def create
    @entry = MenuEntry.new(params.expect(menu_entry: %i[area parent_id]).merge(content))
    save_or_show :new
  end

  def edit
  end

  def update
    @entry.assign_attributes content
    save_or_show :edit
  end

  def destroy
    @entry.destroy!
    redirect_to gestio_menu_entries_path, status: :see_other, notice: t(".deleted", name: @entry.name_ca)
  end

  private

  def content
    fields = params.expect(menu_entry: %i[name_ca name_ja link other_link])
    fields.slice(:name_ca, :name_ja).merge(link: fields[:other_link].presence || fields[:link])
  end

  def save_or_show(form)
    return render(form, status: :unprocessable_content) unless @entry.save

    redirect_to gestio_menu_entries_path, status: :see_other, notice: t("gestio.menu_entries.saved", name: @entry.name_ca)
  end
end
