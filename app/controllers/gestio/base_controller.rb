class Gestio::BaseController < ApplicationController
  layout "gestio"

  # Before the check of the form, which would answer that something is here.
  prepend_before_action { raise ActionController::RoutingError, "Not Found" unless member? }

  private

  # Nobody can sign in yet, so the workspace exists only for the tests.
  def member? = Rails.env.test?
end
