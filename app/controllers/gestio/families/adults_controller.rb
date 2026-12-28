class Gestio::Families::AdultsController < Gestio::BaseController
  before_action -> { @family = Family.find(params[:family_id]) }

  def create
    name, email_address = params.expect(adult: %i[name email_address]).values_at(:name, :email_address)
    adult = Identity.find_by(email_address:)&.contact || Contact.new(name:, email_address:)
    return back(alert: t(".in_another")) if adult.family && adult.family != @family

    # A trial leaves a contact with the mark, and then what a member writes down would go with it.
    (adult.update(family: @family) && adult.kept_unless(@family.test_data)) ? back(notice: t(".added")) : back(alert: adult.errors.full_messages.to_sentence)
  end

  def destroy
    @family.let_go(@family.contacts.find(params[:id])) ? back(notice: t(".removed")) : back(alert: t(".last"))
  end

  private

  def back(**) = redirect_to(gestio_family_path(@family), status: :see_other, **)
end
