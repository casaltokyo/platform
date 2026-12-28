# For a correction whose text somebody changed: it still holds, and goes back to the list.
class Gestio::Corrections::RenewalsController < Gestio::BaseController
  include OneCorrection

  def create = answer(@correction.keep(seen: params[:seen]))
end
