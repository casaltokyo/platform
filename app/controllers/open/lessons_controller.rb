# For a teacher, who is not of the board and marks each lesson with a personal link. It shows the names of their own
# pupils, their packs and what is left of them, and nothing else.
class Open::LessonsController < Open::BaseController
  opened_by_personal_link LessonPack::LINK_TASK
  before_action -> { not_found unless @personal_link.subject.teacher? }
  rate_limit to: 30, within: 1.minute, only: %i[create destroy], with: :too_many_tries
  before_action -> { @pack = packs.find(params.expect(:lesson_pack_id)) }, only: %i[create destroy]

  def index
    @packs = packs.includes(:contact, :lessons).sort_by { [Contact.fold(it.contact&.name), it.expires_on, it.id] }
  end

  def create
    marked = @pack.mark_lesson(given_on: params.expect(:given_on), seen: params.expect(:seen), link: @personal_link)
    back_to_list(marked, notice: t(".marked", count: @pack.left, name: helpers.pupil_name(@pack)))
  end

  def destroy
    back_to_list @pack.undo_lesson(params[:id], only_of_today: true), notice: t(".undone", count: @pack.left, name: helpers.pupil_name(@pack))
  end

  private

  def packs = @personal_link.subject.taught_packs.to_teach

  def back_to_list(done, notice:)
    redirect_to lessons_path(secret: params[:secret]), status: :see_other, **(done ? {notice:} : {alert: @pack.errors.full_messages.first})
  end

  def too_many_tries = redirect_to(lessons_path(secret: params[:secret]), status: :see_other, alert: t("open.too_many_tries"))
end
