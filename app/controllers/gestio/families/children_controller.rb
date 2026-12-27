class Gestio::Families::ChildrenController < Gestio::BaseController
  before_action -> { @family = Family.find(params[:family_id]) }
  before_action -> { @child = @family.children.find(params[:id]) }, only: %i[edit update destroy]

  def new
    @child = @family.children.new
  end

  def create
    @child = @family.children.new(child_params)
    save_or_show :new, t(".added")
  end

  def edit
  end

  def update
    @child.assign_attributes child_params
    save_or_show :edit, t(".saved")
  rescue ActiveRecord::StaleObjectError
    redirect_to edit_gestio_family_child_path(@family, @child), status: :see_other, alert: t("gestio.contacts.changed_meanwhile")
  end

  def destroy
    @child.destroy!
    redirect_to gestio_family_path(@family), status: :see_other, notice: t(".deleted")
  end

  private

  def child_params = params.expect(child: %i[allergies birth_date lock_version name photos_allowed])

  def save_or_show(form, notice)
    return render(form, status: :unprocessable_content) unless @child.save

    redirect_to gestio_family_path(@family), status: :see_other, notice:
  end
end
