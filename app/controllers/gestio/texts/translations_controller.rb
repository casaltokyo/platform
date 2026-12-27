class Gestio::Texts::TranslationsController < Gestio::BaseController
  include RecordWithTexts
  include SavesTexts

  before_action :find_asked, except: :create

  def show
    return head(:no_content) if @asked.working?

    render formats: :turbo_stream
  end

  def create
    if @record.ask_for_translation(language, seen: params[:seen], by: Current.member)
      redirect_to editor_path, status: :see_other
    else
      redirect_to editor_path, status: :see_other, alert: t(".nothing")
    end
  end

  # An answer that found another text than the one it was asked for takes its place all the same.
  def update
    done = @asked.put_in_draft(answer_on_screen, seen: params[:seen], by: Current.member)
    redirect_to editor_path, status: :see_other, **(done ? {} : {alert: t(".impossible")})
  end

  def destroy
    answer_on_screen.discard(by: Current.member)
    redirect_to editor_path, status: :see_other
  end

  private

  def find_asked = @asked = @record.translation_requests.find_by!(language:)

  # Somebody can have asked again since the page was opened: that answer is not decided from here.
  def answer_on_screen = @asked.proposals.find(params[:proposal])
end
