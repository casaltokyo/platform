module RecordWithTexts
  extend ActiveSupport::Concern

  KINDS = [Page, Post, Activity, LegalText, NewsletterIssue, Announcement]

  included do
    before_action :find_record
    before_action -> { flash[:opened_with_page] = params[:opened_with_page] }, if: -> { params.key?(:opened_with_page) }
    helper_method :editor_path, :language
  end

  private

  def find_record
    model = KINDS.find { request.path_parameters.key? :"#{it.model_name.singular}_id" }
    @record = model.find(params[:"#{model.model_name.singular}_id"])
  end

  def language = params[:text_language] || params[:language] || @record.language_written

  def editor_path(record = @record, language: self.language) = polymorphic_path([:gestio, record, :text], language:, locale: nil)
end
