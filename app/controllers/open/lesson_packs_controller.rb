# The page of one pack: what it is and how it is paid, and then what is left of it. Its link never signs anybody in.
class Open::LessonPacksController < Open::BaseController
  def show
    @pack = LessonPack.from_link(params[:secret])
  end
end
