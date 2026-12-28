# The page asks here until the assistant has read the message.
class Gestio::Conversations::ReadingsController < Gestio::BaseController
  include OneConversation

  def show
    # What the assistant says of a message that is not on the page would seem to be of the one that is.
    @changed = params[:seen] != @conversation.mark
    return head(:no_content) if !@changed && @conversation.being_read?

    render formats: :turbo_stream
  end
end
