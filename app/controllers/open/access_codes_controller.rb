class Open::AccessCodesController < Open::BaseController
  # A refused request does not count for the limits after it. So nobody who insists uses up the codes of
  # a person who is somewhere else, nor the tries of the families who share the network of a school.
  rate_limit to: 5, within: 1.hour, only: :create, name: "asking for one from one place", by: -> { [place, address_digest].join(" ") }, with: :too_many_tries
  rate_limit to: 30, within: 15.minutes, only: :create, name: "asking", with: :too_many_tries
  # So that nobody fills somebody's mail, nor gets many codes of one person to guess.
  rate_limit to: 10, within: 1.hour, only: :create, name: "asking for one", by: :address_digest, with: :too_many_tries
  rate_limit to: 30, within: 15.minutes, only: :update, name: "typing", with: :too_many_tries

  before_action(only: %i[show update]) { redirect_to sign_in_path unless asked }

  def new
    @passkey_request = Passkey.request
  end

  # The answer says nothing about the address, neither in the page nor in the time it takes.
  def create
    session[:return_to] = new_passkey_path if params[:to_add_passkey]
    session[:return_to] = family_deletion_path if params[:to_delete_family]
    session[:access] = {id: AccessCode.ask(typed_address).id, email_address: typed_address}
    redirect_to access_code_path, status: :see_other
  end

  def show
  end

  def update
    if (destination = sign_in_by_email { AccessCode.find_by(id: asked["id"])&.use_with(params.expect(:code)) })
      redirect_to destination, status: :see_other
    else
      redirect_to access_code_path, status: :see_other, alert: t(".wrong")
    end
  end

  private

  # The cookie that keeps it has little room.
  def typed_address = params.expect(:email).first(Identity::LONGEST_ADDRESS)
  def address_digest = Digest::SHA256.hexdigest(Identity.normalize_value_for(:email_address, typed_address))
  def asked = session[:access]
  helper_method :asked
end
