module RecordWithTexts
  extend ActiveSupport::Concern

  KINDS = [Page, Post]

  included do
    before_action :find_record
    helper_method :editor_path, :language, :language_written
  end

  private

  def find_record
    model = KINDS.find { request.path_parameters.key? :"#{it.model_name.singular}_id" }
    @record = model.find(params[:"#{model.model_name.singular}_id"])
  end

  def language = params[:text_language] || params[:language] || language_written(@record)
  def language_written(record) = record.newest_editions.first&.language || Edition::LANGUAGES.first

  def editor_path(record = @record, language: self.language) = polymorphic_path([:gestio, record, :text], language:, locale: nil)
end
