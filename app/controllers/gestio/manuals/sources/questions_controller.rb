# The text that a member has seen goes to the assistant.
class Gestio::Manuals::Sources::QuestionsController < Gestio::BaseController
  include OneManualSource

  def create
    return back_to_source if @source.send_text(params.expect(manual_source: [:text])[:text])
    return back_to_source(alert: t("gestio.manuals.sources.changed")) if @source.errors.empty?

    render "gestio/manuals/sources/show", status: :unprocessable_content
  end
end
