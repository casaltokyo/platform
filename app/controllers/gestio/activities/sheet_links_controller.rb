# The links to the list of a session for whoever teaches it.
class Gestio::Activities::SheetLinksController < Gestio::BaseController
  include OneActivity

  def create
    return head(:not_found) unless @activity.for_families?

    link = @activity.sheet_links.new(person: params[:person], expires_at: @activity.sheet_ends_at)
    back_to_list(**(link.save ? {notice: t(".made", person: link.person)} : {alert: t(".no_person")}))
  end

  def destroy
    link = @activity.sheet_links.usable.find(params[:id])
    link.cancel(by: Current.member)
    back_to_list notice: t(".cancelled", person: link.person)
  end

  private

  def back_to_list(**) = redirect_to(gestio_activity_guest_list_path(@activity, anchor: "sheet"), status: :see_other, **)
end
