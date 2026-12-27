module RecordWithTexts
  extend ActiveSupport::Concern

  KINDS = [Page, Post, Activity]

  included do
    before_action :find_record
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
