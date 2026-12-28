# Where a family deletes what the Casal has about it. A browser that stayed signed in is not enough: it asks for a code
# first.
class Open::FamilyDeletionsController < Open::BaseController
  signed_in_only
  rate_limit to: 5, within: 1.day, only: :create, by: -> { Current.identity.id }, with: -> { redirect_to family_path, status: :see_other, alert: t("open.too_many_tries") }
  # Whoever began to read the page in time can finish.
  before_action(only: :create) { redirect_to family_deletion_path, status: :see_other unless Current.session.fresh_from_email?(at: Session::FRESH_FOR.ago) }

  def show
    @deletion = Family::Deletion.new(Current.identity) if Current.session.fresh_from_email?
  end

  def create
    deletion = Family::Deletion.new(Current.identity, children: Array(params[:children]), account: params[:account] == "1", photos: Array(params[:photos]))
    if deletion.nothing_chosen?
      redirect_to family_deletion_path, status: :see_other, alert: t(".nothing_chosen")
    elsif deletion.too_many_photos?
      redirect_to family_deletion_path, status: :see_other, alert: t(".too_many_photos", count: Family::Deletion::MOST_PHOTOS)
    elsif !deletion.carry_out
      redirect_to family_deletion_path, status: :see_other, alert: deletion.refusal
    elsif deletion.account?
      close_session
      redirect_to sign_in_path, status: :see_other, notice: t(deletion.at_once? ? ".all_gone" : ".soon_gone")
    else
      redirect_to family_path, status: :see_other, notice: t(".gone")
    end
  end
end
