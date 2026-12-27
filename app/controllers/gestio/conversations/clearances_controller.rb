# Closes at once those that need no answer, as the list showed them.
class Gestio::Conversations::ClearancesController < Gestio::BaseController
  def create
    closed = params.expect(seen: {}).to_h.count do |id, seen|
      Conversation.find_by(id:)&.settle("no_answer", by: Current.member, seen:)
    rescue Conversation::Conflict
      # Somebody wrote or answered meanwhile, so it stays in the list.
    end
    redirect_to gestio_conversations_path, status: :see_other, notice: t(".closed", count: closed)
  end
end
