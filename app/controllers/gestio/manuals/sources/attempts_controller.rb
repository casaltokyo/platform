# Again after Google did not let us in, for when the file has been shared by now.
class Gestio::Manuals::Sources::AttemptsController < Gestio::BaseController
  include OneManualSource

  def create
    @source.try_again
    back_to_source
  end
end
