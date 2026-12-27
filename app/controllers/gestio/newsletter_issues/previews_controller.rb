# The mail as it would be with what is saved now, approved or not.
class Gestio::NewsletterIssues::PreviewsController < Gestio::BaseController
  include RecordWithTexts

  def show
    editions = @record.newest_editions
    not_found if editions.empty?

    @both = params[:both] == "1" && editions.many?
    editions = editions.select { it.language == language }.presence || editions.first(1) unless @both
    # The one that is shown, which is another than the one asked for when that is missing.
    @shown = editions.sole.language unless @both
    @mail = NewsletterMailer.issue(editions, to: Current.identity.email_address, secret: "mostra")
  end
end
