# Which tabs of the file may be read.
class Gestio::Manuals::Sources::SelectionsController < Gestio::BaseController
  include OneManualSource

  def create
    back_to_source alert: (t(".none") unless @source.pick(params.fetch(:tabs, [])))
  end
end
