# Who is signed in, for the controllers that may ask. The public pages do not include it: they are
# the same for everybody.
module Authentication
  extend ActiveSupport::Concern

  COOKIE = :casal_access
  # The path waits in the cookie of the Rails session, which holds 4 kB in all.
  LONGEST_RETURN = 1000

  private

  def resume_session = Current.session ||= cookies.signed[COOKIE]&.then { Session.resume it }

  def ask_to_sign_in
    session[:return_to] = (request.fullpath if request.get? && request.format.html? && request.fullpath.bytesize <= LONGEST_RETURN)
    redirect_to sign_in_path, status: :see_other
  end

  # A new Rails session, so that nobody who knew the old one shares this one.
  def open_session(identity, by:)
    destination = session[:return_to]
    resume_session&.destroy
    reset_session
    Current.session = identity.sessions.create!(opened_by: by)
    cookies.signed[COOKIE] = {value: Current.session.id, httponly: true, same_site: :lax, expires: Session::LIFETIME}

    workspace = gestio_root_path(locale: nil)
    # Somebody who is not of the board would only find "not found" there.
    destination = nil if !Current.member && destination&.start_with?(workspace)
    way_back(destination) || (Current.member ? workspace : account_path)
  end

  # The language can have changed since the address was kept. Asked last whether it is ours, because
  # without its language /ja//example.com is another site.
  def way_back(path)
    path = helpers.address_in(I18n.locale, helpers.catalan(path)) unless path.nil? || path.start_with?(gestio_root_path(locale: nil))
    url_from path
  end

  def close_session
    Current.session&.destroy
    cookies.delete COOKIE
    reset_session
  end
end
