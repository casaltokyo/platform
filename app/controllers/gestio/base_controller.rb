class Gestio::BaseController < ApplicationController
  layout "gestio"

  before_action { raise ActionController::RoutingError, "Not Found" unless member? }

  private

  # Nobody can sign in yet, so the workspace exists only for the tests.
  def member? = Rails.env.test?
end
