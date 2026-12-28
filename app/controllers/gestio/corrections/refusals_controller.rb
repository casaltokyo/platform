class Gestio::Corrections::RefusalsController < Gestio::BaseController
  include OneCorrection

  def create = answer(@correction.refuse(seen: params[:seen], by: Current.member))
  def destroy = answer(@correction.take_back(seen: params[:seen]))
end
