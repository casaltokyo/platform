class Gestio::NewsletterIssues::SendingsController < Gestio::BaseController
  include RecordWithTexts

  def create
    count = @record.reached_now.size
    outcome =
      if @record.send_out(by: Current.member, seen: params[:seen])
        {notice: t(".done", count:)}
      else
        {alert: @record.obstacles.any? ? t(".refused") : t("gestio.newsletter_issues.obstacles.changed")}
      end
    redirect_to editor_path, status: :see_other, **outcome
  end
end
