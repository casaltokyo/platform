class Gestio::LessonPacks::CancellationsController < Gestio::BaseController
  include OneLessonPack

  def create = back_to_pack(@pack.cancel(by: Current.member), notice: t(".done"))
end
