module OneLessonPack
  extend ActiveSupport::Concern

  included do
    before_action { @pack = LessonPack.find(params[:lesson_pack_id]) }
  end

  private

  def back_to_pack(done, notice:)
    redirect_to gestio_lesson_pack_path(@pack), status: :see_other, **(done ? {notice:} : {alert: @pack.errors.full_messages.first})
  end
end
