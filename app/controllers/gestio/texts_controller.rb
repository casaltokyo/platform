# The editor of the texts of a record, one in each language. Each saves by itself, so
# its answers replace no field: what is being written stays on the screen.
class Gestio::TextsController < Gestio::BaseController
  include RecordWithTexts
  include SavesTexts

  # Turbo asks for the page, reads there that it wants a load of its own, and the browser asks again.
  before_action -> { flash.keep }, only: :show, if: -> { request.headers["X-Turbo-Request-Id"] && !turbo_frame_request? }

  # The text that was live is shown again by the first edition of a draft, which exists only once
  # something is saved.
  def show
    @texts = Edition::LANGUAGES.index_with do |language|
      newest = @record.newest_edition(language)&.tap(&:load_texts)
      {newest:, edition: newest&.live? ? newest.copy : newest || first_text(language)}
    end
  end

  def update
    return render :unchanged, formats: :turbo_stream if params[:unchanged]

    @edition = save_text
    render :saved, formats: :turbo_stream
  end

  def destroy
    @record.discard_draft(language, seen: params[:seen])
    redirect_to @record.current_editions.reset.any? ? editor_path : {controller: @record.model_name.plural, action: :index}, status: :see_other, notice: t(".done")
  end

  private

  def first_text(language)
    @record.source_in_other_language(language)&.copy_to_translate(language) || Edition.new(owner: @record, language:)
  end
end
