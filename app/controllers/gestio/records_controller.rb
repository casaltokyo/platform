# What the records with texts have in common in the workspace. Each kind has a controller of its own that says
# which fields it has besides its texts.
class Gestio::RecordsController < Gestio::BaseController
  include RecordWithTexts

  skip_before_action :find_record
  before_action -> { @record = model.find(params[:id]) }, only: %i[update destroy]

  helper_method :model

  def index
    @edition = Edition.new
    show_list
  end

  # With a title, because the address is made from it.
  def create
    @edition = Edition.new(params.expect(edition: %i[title language]))
    @edition.valid?(:publication)
    @record = model.new(first_fields)
    return show_list(status: :unprocessable_content) if @record.invalid? || @edition.errors.include?(:title) || @edition.errors.include?(:language)

    model.transaction do
      @record.save!
      @record.save_draft(@edition.language, seen: nil, by: Current.member, title: @edition.title, blocks: first_blocks)
      @record.give_address if @record.has_page?
    end
    redirect_to editor_path(language: @edition.language), status: :see_other
  end

  # In a frame, so that the text next to it stays as it is.
  def update
    if save_settings
      redirect_to editor_path, status: :see_other, notice: t("gestio.records.saved")
    else
      render "gestio/texts/settings", status: :unprocessable_content
    end
  end

  def destroy
    name = helpers.record_name(@record)
    if @record.destroy
      redirect_to({action: :index}, status: :see_other, notice: t("gestio.records.deleted", name:))
    else
      redirect_to editor_path, status: :see_other, alert: @record.errors[:base].first
    end
  end

  private

  def show_list(**)
    @records = one_page(for_list(in_order), total: model.count)
    render(list_view, **)
  end

  def list_view = "gestio/records/index"

  def for_list(records) = records.includes(*(:current_address if model < Addressed), :live_editions, current_editions: :source)

  def fields = []

  # What a new one needs besides its title.
  def first_fields = {}

  def first_blocks = [{kind: "text"}]

  def save_settings
    attributes = fields.any? ? params.expect(record: fields) : {}
    # The form of a record without a page has no address, and a change of kind can give it a page just now.
    path = Address.normalize_value_for(:path, "#{model.folder}/#{params.expect(:path)}") if params.key?(:path)

    @record.save_settings attributes, read: params[:settings_read], by: Current.member, typed: {path:}.compact do
      !(path && @record.has_page?) || @record.move_to(path, take: params[:take] == "1")
    end
  end
end
