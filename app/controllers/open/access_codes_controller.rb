# Signing in by email: the form for the address, and the one for the code that the mail brings.
class Open::AccessCodesController < Open::BaseController
  # Many families can share one address of the network, at school or at an event.
  rate_limit to: 30, within: 15.minutes, only: :create, name: "asking", with: :too_many_tries
  # So that nobody fills somebody's mail, nor gets many codes of one person to guess.
  rate_limit to: 10, within: 1.hour, only: :create, name: "asking for one", by: -> { Digest::SHA256.hexdigest Identity.normalize_value_for(:email_address, typed_address) }, with: :too_many_tries
  rate_limit to: 30, within: 15.minutes, only: :update, name: "typing", with: :too_many_tries

  before_action(only: %i[show update]) { redirect_to sign_in_path unless asked }

  def new
    @passkey_request = Passkey.request
  end

  # The answer says nothing about the address, neither in the page nor in the time it takes.
  def create
    session[:access] = {id: AccessCode.ask(typed_address).id, email_address: typed_address}
    redirect_to access_code_path, status: :see_other
  end

  def show
  end

  def update
    if (identity = AccessCode.find_by(id: asked["id"])&.use_with(params.expect(:code)))
      enter_by_email identity
    else
      redirect_to access_code_path, status: :see_other, alert: t(".wrong")
    end
  end

  private

  def typed_address = params.expect(:email)
  def asked = session[:access]
  helper_method :asked
end
