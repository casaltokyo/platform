# The page asks here until the assistant has read the message.
class Gestio::Conversations::ReadingsController < Gestio::BaseController
  include OneConversation

  def show
    return head(:no_content) if @conversation.being_read?

    render formats: :turbo_stream
  end
end
