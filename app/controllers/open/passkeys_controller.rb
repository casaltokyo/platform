class Open::PasskeysController < Open::BaseController
  signed_in_only
  before_action(only: :create) { redirect_to new_passkey_path, status: :see_other unless Current.session.fresh_from_email? }

  def new
    respond_to do |format|
      format.html do
        # Where the person comes back to after the code, when this session is not a new one.
        session[:return_to] = new_passkey_path unless Current.session.fresh_from_email?
        @passkey_request = Passkey.request_for(Current.identity) if Current.session.fresh_from_email?
        @return_to = return_to
      end
      format.json do
        Current.session.fresh_from_email? ? render(json: Passkey.request_for(Current.identity)) : head(:forbidden)
      end
    end
  end

  def create
    if Passkey.add(Current.identity, JSON.parse(params.expect(:answer)), params.expect(:challenge_token), user_agent: request.user_agent)
      redirect_to return_to, status: :see_other, notice: t(".added")
    else
      redirect_to new_passkey_path(return_to:), status: :see_other, alert: t(".refused")
    end
  end

  def destroy
    Current.identity.remove_passkey params[:id], keep: Current.session
    redirect_to account_path, status: :see_other, notice: t(".removed")
  end

  private

  # A path and not a whole address: url_from accepts javascript: with our own host, and the page has a link to it.
  def return_to = url_from(params[:return_to].to_s[%r{\A/.*}]) || account_path
end
