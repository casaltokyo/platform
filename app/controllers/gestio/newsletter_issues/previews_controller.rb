# The mail as it would be with what is saved now, approved or not.
class Gestio::NewsletterIssues::PreviewsController < Gestio::BaseController
  include RecordWithTexts

  def show
    editions = Edition::LANGUAGES.filter_map { @record.newest_edition(it) }
    @both = params[:both] == "1" && editions.many?
    editions = editions.select { it.language == language }.presence || editions.first(1) unless @both
    @mail = NewsletterMailer.issue(editions, to: Current.identity.email_address, secret: "mostra")
  end
end
