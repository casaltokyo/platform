class Gestio::NewsletterIssuesController < Gestio::RecordsController
  private

  def model = NewsletterIssue
  def in_order = NewsletterIssue.newest_first
  def fields = %i[subject]
  def first_fields = params.expect(record: fields)
  def first_blocks = @record.first_blocks(@edition.language)

  def list_view = "gestio/newsletter_issues/index"

  def show_list(**)
    @record ||= NewsletterIssue.new
    super
  end
end
