class Gestio::NewsletterIssuesController < Gestio::RecordsController
  private

  def model = NewsletterIssue
  def in_order = NewsletterIssue.newest_first
  def fields = %i[subject]
  def first_fields = params.expect(record: %i[subject])
  def first_blocks = @record.first_blocks(@edition.language)

  def show_list(**)
    @record ||= NewsletterIssue.new
    @records = one_page(for_list(in_order), total: NewsletterIssue.count)
    render("gestio/newsletter_issues/index", **)
  end
end
