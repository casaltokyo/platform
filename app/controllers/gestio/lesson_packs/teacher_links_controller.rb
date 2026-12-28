class Gestio::LessonPacks::TeacherLinksController < Gestio::BaseController
  include OneLessonPack

  before_action -> { @teacher = @pack.teacher or not_found }
  before_action -> { not_found unless @teacher.teacher? }, only: :create

  def create
    @teacher.links_to_tasks.create! task: LessonPack::LINK_TASK, person: @teacher.label, expires_at: LessonPack.teacher_links_end_at
    back_to_pack true, notice: t(".made", person: @teacher.label)
  end

  def destroy
    LessonPack.links_of(@teacher).find(params[:id]).cancel(by: Current.member)
    back_to_pack true, notice: t(".cancelled", person: @teacher.label)
  end
end
