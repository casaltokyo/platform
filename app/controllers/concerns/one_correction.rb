# Each correction is a frame of the page, so that whoever goes through the list stays where they are.
module OneCorrection
  extend ActiveSupport::Concern

  included do
    before_action :find_correction
  end

  private

  def find_correction = @correction = Correction.find(params[:correction_id] || params[:id])

  # Without errors, somebody else was first.
  def answer(done)
    return redirect_to(gestio_correction_path(@correction), status: :see_other) if done

    @not_done = @correction.errors.map(&:message).to_sentence(locale: :ca).upcase_first.presence || t("gestio.corrections.not_done")
    @correction.reload
    render "gestio/corrections/show", status: :conflict
  end
end
