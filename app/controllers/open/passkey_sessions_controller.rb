class Open::PasskeySessionsController < Open::BaseController
  rate_limit to: 30, within: 15.minutes, only: :create, with: :too_many_tries

  def new = render(json: Passkey.request)

  def create
    if (destination = sign_in_with_passkey)
      redirect_to destination, status: :see_other
    else
      redirect_to sign_in_path, status: :see_other, alert: t(".refused")
    end
  end

  private

  # In one transaction, so that removing the passkey of a lost phone at this moment also closes this session.
  def sign_in_with_passkey
    Passkey.transaction do
      Passkey.authenticate(JSON.parse(params.expect(:answer)), params.expect(:challenge_token))&.then { open_session it.identity, by: :passkey }
    end
  end
end
