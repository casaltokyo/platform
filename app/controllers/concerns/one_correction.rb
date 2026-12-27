# Each correction is a frame of the page, so that whoever goes through the list stays where they are.
module OneCorrection
  extend ActiveSupport::Concern

  included do
    before_action :find_correction
  end

  private

  def find_correction = @correction = Correction.find(params[:correction_id] || params[:id])

  # Shows it as it is now. When nothing was done, because somebody else was first, it says so.
  def answer(done)
    return redirect_to(gestio_correction_path(@correction), status: :see_other) if done

    @correction.reload
    @not_done = true
    render "gestio/corrections/show", status: :conflict
  end
end
