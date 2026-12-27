require "application_system_test_case"

# Chrome takes a passkey only from an address that ends in its name, and accepts these two.
class PasskeySystemTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper

  NEW_SITE, OLD_SITE = %w[nou www].map { "http://#{it}.casal.localhost" }

  setup do
    visit "/up"
    @origins, WebAuthn.configuration.allowed_origins = WebAuthn.configuration.allowed_origins, [NEW_SITE, OLD_SITE].map { "#{it}:#{port}" }
    @authenticator = page.driver.browser.add_virtual_authenticator(
      Selenium::WebDriver::VirtualAuthenticatorOptions.new(transport: :internal, resident_key: true, user_verification: true, user_verified: true)
    )
    Capybara.app_host = "#{NEW_SITE}:#{port}"
  end

  teardown do
    @authenticator.remove!
    WebAuthn.configuration.allowed_origins = @origins
    Capybara.app_host = nil
  end

  test "a member signs in by code, adds a passkey, signs out, and signs in with it here and at the other address" do
    visit sign_in_path
    perform_enqueued_jobs do
      fill_in "Adreça electrònica", with: "anna@example.com"
      click_on "Envia'm un codi"
      assert_selector "h1", text: "Escriu el codi"
    end
    fill_in "Codi de sis xifres", with: Fake::PostmarkGateway.sent.last[:mail].subject[/\d{6}/]
    click_on "Entra"
    click_on "Afegeix una clau d'accés"
    assert_selector "h1", text: "Inici"

    open_from_menu "Configuració", "El meu compte"
    assert_text "Encara no s'ha fet servir"
    click_on "Surt"
    click_on "Entra amb una clau d'accés"
    assert_selector "h1", text: "Inici"

    Capybara.app_host = "#{OLD_SITE}:#{port}"
    visit sign_in_path
    click_on "Entra amb una clau d'accés"
    assert_selector "h1", text: "Inici"
    assert_equal "www.casal.localhost", URI(current_url).host
  end

  test "without a passkey in the device the page says so and keeps the form for the email" do
    visit sign_in_path
    @authenticator.remove!
    @authenticator = page.driver.browser.add_virtual_authenticator(
      Selenium::WebDriver::VirtualAuthenticatorOptions.new(transport: :internal, resident_key: true, user_verification: true, user_consenting: false)
    )
    assert_no_text "No s'ha fet servir cap clau"
    execute_script "navigator.credentials.get = () => Promise.reject(new DOMException('', 'NotAllowedError'))"
    click_on "Entra amb una clau d'accés"

    assert_text "No s'ha fet servir cap clau d'accés"
    assert_field "Adreça electrònica"
  end

  test "a page that has been open for some minutes asks for a new challenge" do
    visit sign_in_path
    before = request_in_page
    execute_script "const now = Date.now; Date.now = () => now() + 5 * 60 * 1000"

    assert_selector("form[data-controller=passkey]", wait: 10) { it["data-passkey-request-value"] != before }
    assert_not_equal before, request_in_page
  end

  test "a challenge that could not be fetched is asked for again, and the button waits for it" do
    visit sign_in_path
    before = request_in_page
    execute_script <<~JS
      window.online = window.fetch
      window.fetch = () => Promise.reject(new TypeError("offline"))
    JS
    come_back_after 5
    assert_button "Entra amb una clau d'accés", disabled: true

    execute_script "window.fetch = async () => { window.refused = true; return Response.json({ error: 'no' }, { status: 500 }) }"
    assert_button "Entra amb una clau d'accés", disabled: true
    page.document.synchronize(10) { evaluate_script("window.refused") || raise(Capybara::ElementNotFound) }
    assert_equal before, request_in_page

    execute_script "window.fetch = window.online"
    assert_button "Entra amb una clau d'accés", disabled: false, wait: 10
    assert_not_equal before, request_in_page
  end

  test "the page that adds a passkey asks for a code once the session is not a new one" do
    sign_in identities(:anna)
    visit new_passkey_path
    assert_button "Afegeix una clau d'accés"
    Session.update_all created_at: 16.minutes.ago
    come_back_after 16

    assert_button "Envia'm un codi"
    assert_no_button "Afegeix una clau d'accés"
  end

  test "the page that adds a passkey sends to the form once the session is closed" do
    sign_in identities(:anna)
    visit new_passkey_path
    assert_button "Afegeix una clau d'accés"
    Session.delete_all
    come_back_after 5

    assert_field "Adreça electrònica"
  end

  test "a new challenge is asked for once, and only when the old one is getting old" do
    visit sign_in_path
    execute_script "window.requests = 0; window.fetch = () => { window.requests++; return new Promise(() => {}) }"
    come_back_after 2
    assert_equal 0, evaluate_script("window.requests")

    come_back_after 5
    execute_script 'document.dispatchEvent(new Event("visibilitychange"))'

    assert_equal 1, evaluate_script("window.requests")
  end

  test "the button is off while the answer travels, and on again after a no" do
    visit sign_in_path
    execute_script <<~JS
      navigator.credentials.get = () => new Promise((resolve, reject) => { window.answer = resolve; window.refuse = () => reject(new DOMException("no", "NotAllowedError")) })
      HTMLFormElement.prototype.requestSubmit = () => { window.sent = true }
    JS
    click_on "Entra amb una clau d'accés"
    assert_button "Entra amb una clau d'accés", disabled: true
    execute_script "window.refuse()"
    assert_button "Entra amb una clau d'accés", disabled: false

    click_on "Entra amb una clau d'accés"
    execute_script "window.answer({})"
    assert evaluate_async_script("setTimeout(() => arguments[0](window.sent), 100)")
    assert_button "Entra amb una clau d'accés", disabled: true
  end

  test "an answer that does not reach the server leaves a new challenge and the button" do
    visit sign_in_path
    before = request_in_page
    execute_script <<~JS
      navigator.credentials.get = async () => ({})
      const real = window.fetch
      window.fetch = (url, options) => options.method?.toUpperCase() === "POST" ? Promise.reject(new TypeError("offline")) : real(url, options)
    JS
    click_on "Entra amb una clau d'accés"

    assert_text "No s'ha fet servir cap clau d'accés"
    assert_button "Entra amb una clau d'accés", disabled: false
    assert_not_equal before, request_in_page
  end

  test "a page that the person has left asks for nothing and does not reload the next one" do
    sign_in identities(:anna)
    visit new_passkey_path
    execute_script <<~JS
      const real = window.fetch
      window.requests = 0
      window.fetch = (url, options) => {
        if (!String(url).endsWith(".json")) return real(url, options)
        window.requests++
        return new Promise((resolve) => { window.refuse = () => resolve(new Response(null, { status: 403 })) })
      }
    JS
    come_back_after 5
    click_on "Ara no"
    assert_selector "h1", text: "El meu compte"
    execute_script "window.refuse()"

    # Longer than the 5 seconds between two looks at the clock.
    execute_script "setTimeout(() => document.body.append('Sis segons'), 6000)"
    assert_text "Sis segons", wait: 10
    assert_equal 1, evaluate_script("window.requests")
  end

  test "a button that is pressed with an old challenge gets a new one before the finger is asked for" do
    visit sign_in_path
    before = request_in_page
    execute_script <<~JS
      window.asked = 0
      navigator.credentials.get = () => { window.asked++; return new Promise(() => {}) }
      const now = Date.now
      Date.now = () => now() + 11 * 60 * 1000
      document.querySelector("[data-passkey-target=button]").click()
    JS
    assert_button "Entra amb una clau d'accés", disabled: false
    assert_not_equal before, request_in_page
    assert_equal 0, evaluate_script("window.asked")

    click_on "Entra amb una clau d'accés"
    assert_equal 1, evaluate_script("window.asked")
  end

  test "leaving the page closes the window that asks for the finger" do
    sign_in identities(:anna)
    visit new_passkey_path
    execute_script "navigator.credentials.create = ({ signal }) => { window.signal = signal; return new Promise((resolve, reject) => signal.addEventListener('abort', () => reject(signal.reason))) }"
    click_on "Afegeix una clau d'accés"
    assert_equal false, evaluate_script("window.signal.aborted")
    click_on "Ara no"

    assert_selector "h1", text: "El meu compte"
    assert evaluate_script("window.signal.aborted")
  end

  test "a passkey that the server refuses leaves the reason and a button that works" do
    sign_in identities(:anna)
    visit new_passkey_path
    click_on "Afegeix una clau d'accés"
    assert_selector "h1", text: "El meu compte"
    Passkey.delete_all
    click_on "Surt"
    click_on "Entra amb una clau d'accés"

    assert_text "Aquesta clau d'accés no serveix"
    assert_button "Entra amb una clau d'accés", disabled: false
  end

  test "while the browser asks for the finger, the page neither renews its challenge nor leaves" do
    visit sign_in_path
    before = request_in_page
    execute_script <<~JS
      window.requests = 0
      window.fetch = () => { window.requests++; return new Promise(() => {}) }
      navigator.credentials.get = () => new Promise((resolve, reject) => { window.refuse = () => reject(new DOMException("no", "NotAllowedError")) })
    JS
    click_on "Entra amb una clau d'accés"
    come_back_after 5
    assert_equal [0, before], [evaluate_script("window.requests"), request_in_page]

    execute_script "window.refuse()"
    assert_text "No s'ha fet servir cap clau d'accés"
    assert_equal 1, evaluate_script("window.requests")
  end

  test "a browser without passkeys shows the form for the email and no button" do
    # The script stays only for the host of the page that is open.
    visit "/up"
    script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: "delete window.PublicKeyCredential")
    visit sign_in_path
    assert_field "Adreça electrònica"
    assert evaluate_script("window.PublicKeyCredential === undefined")
    assert evaluate_async_script("import('controllers').then(() => setTimeout(arguments[0], 200, true))")
    assert_selector "form[data-controller=passkey]", visible: :hidden
    assert_no_button "Entra amb una clau d'accés"

    perform_enqueued_jobs do
      fill_in "Adreça electrònica", with: "anna@example.com"
      click_on "Envia'm un codi"
      assert_selector "h1", text: "Escriu el codi"
    end
    fill_in "Codi de sis xifres", with: Fake::PostmarkGateway.sent.last[:mail].subject[/\d{6}/]
    click_on "Entra"
    assert_selector "h1", text: "Inici"
  ensure
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", **script)
  end

  private

  def port = page.server.port

  def come_back_after(minutes)
    execute_script "const now = Date.now; Date.now = () => now() + #{minutes} * 60 * 1000; document.dispatchEvent(new Event('visibilitychange'))"
  end

  def request_in_page = find("form[data-controller=passkey]")["data-passkey-request-value"]
end
