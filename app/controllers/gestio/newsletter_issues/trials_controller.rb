class Gestio::NewsletterIssues::TrialsController < Gestio::BaseController
  include RecordWithTexts

  def create
    not_found if @record.newest_editions.empty?
    return redirect_to(editor_path, status: :see_other, alert: t(".part_off")) unless PostmarkGateway.ready?(part: :newsletter)

    NewsletterMailer.trial(@record, Current.member).deliver_later
    redirect_to editor_path, status: :see_other, notice: t(".done", address: Current.member.email_address)
  end
end
