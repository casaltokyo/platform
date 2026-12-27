class Gestio::BaseController < ApplicationController
  include Authentication

  layout "gestio"

  # Before the check of the form, which would answer that something is here.
  prepend_before_action :members_only
  prepend_before_action :no_store

  private

  # Asked on each request, so a member who is removed is out at once. A participant is told that
  # nothing is here. Somebody who is not signed in can be a member, and gets the form.
  def members_only
    return ask_to_sign_in unless resume_session
    raise ActionController::RoutingError, "Not Found" unless Current.member
  end
end
