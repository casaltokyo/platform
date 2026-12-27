# The text in one language, asked of the assistant from the other.
class Gestio::Texts::TranslationsController < Gestio::BaseController
  include RecordWithTexts
  include SavesTexts

  before_action :find_asked, except: :create

  # The editor asks here every few seconds while the assistant works.
  def show
    return head(:no_content) if @asked.stage == "working"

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
    done = @asked.put_in_draft(@asked.latest, seen: params[:seen], by: Current.member)
    redirect_to editor_path, status: :see_other, **(done ? {} : {alert: t(".impossible")})
  end

  def destroy
    @asked.latest.discard(by: Current.member)
    redirect_to editor_path, status: :see_other
  end

  private

  def find_asked = @asked = @record.translation_requests.find_by!(language:)
end
