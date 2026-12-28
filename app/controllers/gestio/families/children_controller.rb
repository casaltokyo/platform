class Gestio::Families::ChildrenController < Gestio::BaseController
  before_action -> { @family = Family.find(params[:family_id]) }
  before_action -> { @child = @family.children.find(params[:id]) }, only: %i[edit update destroy]

  def new
    @child = @family.children.new
  end

  def create
    saved = Family.transaction do
      # Before the child, which would be invented as its family is.
      @family.keep_for_good
      @child = @family.children.new(child_params)
      @child.save || raise(ActiveRecord::Rollback)
    end
    save_or_show :new, saved, t(".added")
  end

  def edit
  end

  def update
    save_or_show :edit, @child.save_settings(child_params, read: params[:settings_read], by: Current.member), t(".saved")
  end

  def destroy
    said = @child.destroy ? {notice: t(".deleted")} : {alert: @child.errors.full_messages.to_sentence}
    redirect_to gestio_family_path(@family), status: :see_other, **said
  end

  private

  def child_params = params.expect(child: %i[allergies birth_date name photos_allowed])

  def save_or_show(form, saved, notice)
    return render(form, status: :unprocessable_content) unless saved

    redirect_to gestio_family_path(@family), status: :see_other, notice:
  end
end
