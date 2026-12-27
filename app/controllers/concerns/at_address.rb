# A public controller whose show action is the page of a record at its address. The record is in
# @record, and @edition is its text: in the language of the address, or in the other one when that is
# the only one.
module AtAddress
  extend ActiveSupport::Concern

  included do
    before_action :find_record, if: -> { action_name == "show" }
  end

  private

  def find_record
    path = Address.catalan(Address.decode(request.path))
    address = Address.current.find_by(path:)
    # Written in capitals or with a slash at the end, it leads to the page as any other address does.
    return lead_to_page unless address && address.path == path

    @record = address.owner
    # With its part off, the route of another controller leaves its addresses to the last one.
    return not_found unless @record.class.shown_at == "#{controller_path}##{action_name}"

    @edition = @record.edition_for(I18n.locale) if @record.visible?
    not_found unless @edition
  end

  def languages_here = @record ? super.select { @record.live_edition it } : super

  def lead_to_page
    destination = Address.leading_from(request.path)&.destination or return not_found
    redirect_to helpers.address_in(I18n.locale, destination), status: :moved_permanently
  end

  def not_found = raise(ActionController::RoutingError, "Not Found")
end
