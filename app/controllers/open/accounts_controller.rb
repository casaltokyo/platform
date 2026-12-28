class Open::AccountsController < Open::BaseController
  signed_in_only

  def show
    @passkeys = Current.identity.passkeys.order(:created_at)
    @lesson_packs = Current.identity.contact&.lesson_packs&.includes(:lessons)&.not_cancelled&.newest_first&.reject(&:link_over?)
  end
end
