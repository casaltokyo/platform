class Open::PasskeySessionsController < Open::BaseController
  rate_limit to: 30, within: 15.minutes, only: :create, with: :too_many_tries

  # A new challenge, for a page that has been open for a while.
  def new = render(json: Passkey.request)

  def create
    if (passkey = Passkey.authenticate(JSON.parse(params.expect(:answer)), params.expect(:challenge_token)))
      redirect_to open_session(passkey.identity, by: :passkey), status: :see_other
    else
      redirect_to sign_in_path, status: :see_other, alert: t(".refused")
    end
  end
end
