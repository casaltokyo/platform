class Open::LessonPackConfirmationsController < Open::BaseController
  def create
    pack = LessonPack.from_link(params[:secret]) or return redirect_to(lesson_pack_path, status: :see_other)
    unless pack.go_to_pay(seen: params[:seen], consent: params[:consent], reader: Current.identity&.contact)
      return redirect_to(lesson_pack_path(secret: params[:secret]), status: :see_other, alert: pack.errors.full_messages.first)
    end

    go_to_payment pack
  end
end
