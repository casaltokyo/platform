class Gestio::PreviewLinksController < Gestio::BaseController
  include RecordWithTexts

  OPEN_FOR = 14.days

  # Until the end of the day that the page names.
  def create
    @preview_link = @record.personal_links.new(task: "preview", person: params[:person], expires_at: OPEN_FOR.from_now.end_of_day)
    if @preview_link.save
      redirect_to editor_path, status: :see_other, notice: t(".made", person: @preview_link.person)
    else
      render "gestio/texts/settings", status: :unprocessable_content
    end
  end

  def destroy
    link = @record.preview_links.find(params[:id])
    link.cancel(by: Current.member)
    redirect_to editor_path, status: :see_other, notice: t(".cancelled", person: link.person)
  end
end
