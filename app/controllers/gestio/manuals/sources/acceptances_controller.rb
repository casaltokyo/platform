# What a member takes of the draft goes into the manual.
class Gestio::Manuals::Sources::AcceptancesController < Gestio::BaseController
  include OneManualSource

  def create
    return back_to_source(alert: t("gestio.manuals.sources.changed")) unless @source.accept(params.fetch(:pieces, []), by: Current.member)

    redirect_to gestio_manual_path(@manual), status: :see_other, notice: t(".done")
  end
end
