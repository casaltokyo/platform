class Gestio::LessonPacks::StopsController < Gestio::BaseController
  include OneLessonPack

  before_action -> { redirect_to gestio_lesson_pack_path(@pack), status: :see_other, alert: t("gestio.lesson_packs.stops.over") unless @pack.can_be_stopped? }

  def new
    @stop = {}
  end

  def create
    @stop = params.expect(stop: %i[because number note]).to_h.symbolize_keys
    stopped = @pack.stop(**@stop, seen: params[:seen], by: Current.member)
    return back_to_pack(stopped, notice: t(@pack.paid_before_platform? ? ".done_by_hand" : ".done")) if stopped || !@pack.can_be_stopped?

    render :new, status: :unprocessable_content
  end
end
