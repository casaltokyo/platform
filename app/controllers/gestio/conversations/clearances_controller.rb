# Closes at once those that need no answer, as the list showed them.
class Gestio::Conversations::ClearancesController < Gestio::BaseController
  def create
    closed = params.expect(conversations: [[:id, :seen]]).count do |shown|
      Conversation.find_by(id: shown[:id])&.settle "no_answer", by: Current.member, seen: shown[:seen]
    rescue Conversation::Conflict
      # Somebody wrote or answered meanwhile, so it stays in the list.
    end
    redirect_to gestio_conversations_path, status: :see_other, notice: t(".closed", count: closed)
  end
end
