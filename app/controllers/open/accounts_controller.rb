class Open::AccountsController < Open::BaseController
  signed_in_only

  def show
    @passkeys = Current.identity.passkeys.order(:created_at)
  end
end
