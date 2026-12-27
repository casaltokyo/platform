class Gestio::MembersController < Gestio::BaseController
  def index
    @member = Member.new
    load_members
  end

  def create
    @member = Member.new(params.expect(member: %i[name email_address]).merge(added_by: Current.member))

    if @member.save
      redirect_to gestio_members_path, status: :see_other, notice: t(".added", name: @member.name)
    else
      load_members
      render :index, status: :unprocessable_content
    end
  end

  def destroy
    member = Member.current.find(params[:id])

    if member.remove(by: Current.member)
      redirect_to gestio_members_path, status: :see_other, notice: t(".removed", name: member.name)
    else
      redirect_to gestio_members_path, status: :see_other, alert: t(".refused")
    end
  end

  private

  def load_members
    @members = Member.current.includes(:identity, :added_by).order(:name)
    @removed = Member.removed.includes(:removed_by).order(removed_at: :desc)
  end
end
