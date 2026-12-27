class Gestio::GlossaryEntriesController < Gestio::BaseController
  before_action :find_entry, only: %i[edit update destroy]

  def index
    @entry = GlossaryEntry.new
    load_entries
  end

  def create
    @entry = GlossaryEntry.new(entry_params)

    if @entry.save
      redirect_to gestio_glossary_entries_path(anchor: helpers.dom_id(@entry)), status: :see_other, notice: t(".added", word: @entry.catalan)
    else
      load_entries
      render :index, status: :unprocessable_content
    end
  end

  def edit
  end

  def update
    if @entry.update(entry_params)
      redirect_to gestio_glossary_entries_path(anchor: helpers.dom_id(@entry)), status: :see_other, notice: t(".saved", word: @entry.catalan)
    else
      render :edit, status: :unprocessable_content
    end
  end

  def destroy
    @entry.destroy!
    redirect_to gestio_glossary_entries_path, status: :see_other, notice: t(".deleted", word: @entry.catalan)
  end

  private

  def find_entry = @entry = GlossaryEntry.find(params[:id])
  def entry_params = params.expect(glossary_entry: %i[catalan japanese note])

  def load_entries
    @query = params[:q].to_s
    @entries = GlossaryEntry.search(@query)
    @calls = AssistantCall.this_month
  end
end
