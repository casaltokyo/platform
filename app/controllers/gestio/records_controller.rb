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
      @record.save_draft(@edition.language, seen: nil, by: Current.member, title: @edition.title, blocks: [{kind: "text"}])
      @record.give_address
    end
    redirect_to editor_path(language: @edition.language), status: :see_other
  end

  # In a frame, so that the text next to it stays as it is.
  def update
    had_page = @record.has_page?
    if save_settings
      flash[:reopen] = had_page != @record.has_page?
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
    render("gestio/records/index", **)
  end

  def for_list(records) = records.includes(:current_address, :live_editions, current_editions: :source)

  def fields = []

  # What a new one needs besides its title.
  def first_fields = {}

  def save_settings
    model.transaction do
      # Somebody may have announced it since it was read, and what can be changed depends on that.
      @record.lock!
      @record.assign_attributes params.expect(record: fields) if fields.any?
      saved = @record.save && move
      saved || raise(ActiveRecord::Rollback)
    end
  end

  # The form of a record without a page has no address, and a change of kind can give it a page just now.
  def move = !(@record.has_page? && params.key?(:path)) || @record.move_to("#{model.folder}/#{params.expect(:path)}", take: params[:take] == "1")
end
