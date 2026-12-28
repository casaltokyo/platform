class Gestio::CorrectionsController < Gestio::BaseController
  include OneCorrection

  skip_before_action :find_correction, only: :index

  def index
    @list = Correction::List.new
    @unread = TextReading.unread.size
  end

  def show
  end

  def edit
  end

  # The words may be HTML, and stay as they were written.
  def update
    return answer(true) if @correction.reword(seen: params[:seen], **params.expect(correction: %i[new_words new_meaning]).to_h.symbolize_keys)

    @correction.errors.any? ? render(:edit, status: :unprocessable_content) : answer(false)
  end
end
