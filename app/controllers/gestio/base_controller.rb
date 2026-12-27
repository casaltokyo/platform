class Gestio::BaseController < ApplicationController
  include Authentication

  IN_A_LIST = 50

  layout "gestio"

  # Before the check of the form, which would answer that something is here.
  prepend_before_action :members_only
  prepend_before_action :no_store

  private

  # Asked on each request, so a member who is removed is out at once. A participant is told that
  # nothing is here. Somebody who is not signed in can be a member, and gets the form.
  def members_only
    return ask_to_sign_in unless resume_session
    not_found unless Current.member
  end

  def one_page(records, total:)
    @page = [params[:page].to_i, 1].max
    @pages = [total.ceildiv(IN_A_LIST), 1].max
    records.limit(IN_A_LIST).offset((@page - 1) * IN_A_LIST)
  end

  # The same for a list in memory.
  def one_page_of(list)
    @page = [params[:page].to_i, 1].max
    @pages = [list.size.ceildiv(IN_A_LIST), 1].max
    list.slice((@page - 1) * IN_A_LIST, IN_A_LIST) || []
  end
end
