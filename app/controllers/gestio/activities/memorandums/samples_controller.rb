class Gestio::Activities::Memorandums::SamplesController < Gestio::BaseController
  def update
    @activity = Activity.find(params[:activity_id])
    @sample = GrantSample.of(@activity)
    saved = @sample.save_settings(params.expect(grant_sample: {photo_ids: []}), read: params[:settings_read], by: Current.member)
    return render("gestio/activities/memorandums/show", status: :unprocessable_content) unless saved

    redirect_to gestio_activity_memorandum_path(@activity, anchor: "photos"), status: :see_other, notice: t(".saved")
  end
end
