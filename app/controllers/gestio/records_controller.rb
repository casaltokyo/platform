# What pages and posts have in common in the workspace. Each has a controller of its own that says
# which fields it has besides its texts.
class Gestio::RecordsController < Gestio::BaseController
  include RecordWithTexts

  IN_A_LIST = 50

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
    return show_list(status: :unprocessable_content) if @edition.errors.include?(:title) || @edition.errors.include?(:language)

    @record = model.transaction do
      model.create!.tap do |record|
        record.save_draft(@edition.language, seen: nil, by: Current.member, title: @edition.title, blocks: [{kind: "text"}])
        record.move_to record.suggested_path
      end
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
    @page = [params[:page].to_i, 1].max
    @pages = [model.count.ceildiv(IN_A_LIST), 1].max
    @records = in_order.includes(:current_address, :live_editions, current_editions: :source).limit(IN_A_LIST).offset((@page - 1) * IN_A_LIST)
    render("gestio/records/index", **)
  end

  def fields = []

  def save_settings
    model.transaction do
      @record.assign_attributes params.fetch(:record, {}).permit(*fields)
      saved = @record.save && move
      saved || raise(ActiveRecord::Rollback)
    end
  end

  def move = @record.move_to("#{model.folder}/#{params.expect(:path)}", take: params[:take] == "1")
end
