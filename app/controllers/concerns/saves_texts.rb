# Saves what the editor sends. When it cannot, it answers with a sentence and nothing else, because
# the text exists only on that screen.
module SavesTexts
  extend ActiveSupport::Concern

  included do
    # Whoever signed in again in another tab sends the token of the session before. The editor repeats
    # the save with this one. Another site cannot read it.
    rescue_from(ActionController::InvalidAuthenticityToken) { head :forbidden, "X-CSRF-Token" => form_authenticity_token }
    rescue_from(Edition::Conflict) { |conflict| refuse_text "conflict", status: :conflict, edition: conflict.edition }
  end

  private

  def save_text
    @record.save_draft(language, seen: params[:seen], attempt: params[:opened]&.then { "#{it} #{params[:seen]}" }, translated_from: params[:translated_from],
      by: Current.member, title: params[:title], blocks:).tap { response.set_header "Text-Mark", it.mark }
  end

  # In the order of the page, which is the order of the fields. Those between "opens" and "closes" are in
  # a column of the block before.
  def blocks
    open = [[]]
    params.fetch(:blocks, ActionController::Parameters.new).each_pair do |id, fields|
      if fields.key?(:opens)
        open.last.last.fetch(:columns) << []
        open << open.last.last[:columns].last
      elsif fields.key?(:closes)
        open.pop
      else
        open.last << block(id, fields)
      end
    end
    open.sole
  end

  def block(id, fields)
    kind = fields.expect(:kind)
    model = Block.of_kind(kind)
    contents = fields.permit(*model::FIELDS)
    # A field that is missing belongs to an editor that has not started yet. It is not an empty one.
    model.field_names.each { contents.fetch it }
    {id:, kind:, hidden: fields[:hidden] == "1", columns: [], **contents.to_h.symbolize_keys}
  end

  def refuse_text(reason, status:, edition: nil)
    render "gestio/texts/refused", formats: :turbo_stream, status:, locals: {reason:, edition:}
  end

  # The form for signing in would take the place of the text.
  def ask_to_sign_in
    (request.get? || request.head?) ? super : refuse_text("signed_out", status: :unauthorized)
  end
end
