# sign_in(members(:anna)) or, for somebody who is not of the board, sign_in(identities(:carla)).
module SigningIn
  def sign_in(person, opened_by: "email", **)
    identity = person.is_a?(Member) ? person.identity : person
    identity.sessions.create!(opened_by:, **).tap { keep_in_browser Authentication::COOKIE, signed_cookie(it) }
  end

  private

  def keep_in_browser(name, value)
    return cookies[name] = value unless respond_to? :page

    # A cookie needs a page of its host.
    visit "/up"
    page.driver.browser.manage.add_cookie name: name.to_s, value: CGI.escape(value)
  end

  def signed_cookie(session)
    ActionDispatch::TestRequest.create.cookie_jar.tap { it.signed[Authentication::COOKIE] = session.id }[Authentication::COOKIE]
  end
end
ActiveSupport.on_load(:action_dispatch_integration_test) { include SigningIn }
ActiveSupport.on_load(:action_dispatch_system_test_case) { include SigningIn }
