class Gestio::ImportMatchesController < Gestio::BaseController
  def index
    @certain, @others = ImportMatch.waiting.partition(&:certain?)
  end

  # The ones that are marked, or the one whose button was pressed.
  def create
    joined, left = Array(params[:same]).partition { ImportMatch.join it }
    redirect_to gestio_import_matches_path, status: :see_other, **(left.any? ? {alert: t(".not_joined", count: left.size)} : {notice: t(".done", count: joined.size)})
  end

  def destroy
    done = ImportMatch.keep_apart(params.expect(:apart), by: Current.member)
    redirect_to gestio_import_matches_path, status: :see_other, **(done ? {notice: t(".done")} : {alert: t(".gone")})
  end
end
