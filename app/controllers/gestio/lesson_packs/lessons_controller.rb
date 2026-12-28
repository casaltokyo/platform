class Gestio::LessonPacks::LessonsController < Gestio::BaseController
  include OneLessonPack

  def create
    back_to_pack @pack.mark_lesson(given_on: params.expect(:given_on), seen: params.expect(:seen), by: Current.member), notice: t(".marked")
  end

  def destroy = back_to_pack(@pack.undo_lesson(params[:id]), notice: t(".undone"))
end
