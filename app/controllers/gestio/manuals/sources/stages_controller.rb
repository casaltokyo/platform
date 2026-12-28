# The page asks here until there is something new to see. Not at its own address: after a form Turbo asks for
# the page as a stream too.
class Gestio::Manuals::Sources::StagesController < Gestio::BaseController
  include OneManualSource

  def show
    return head(:no_content) if @source.stage.in? %w[asking reading]

    render turbo_stream: turbo_stream.refresh(request_id: nil)
  end
end
