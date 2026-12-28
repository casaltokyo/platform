require "application_system_test_case"
require "support/contrast"

class NavigationTest < ApplicationSystemTestCase
  include Contrast

  MENU = ["Inici", "Classes de català", "Patufets", "Contacte", "Donatius", "Activitats", "Notícies"]
  PATUFETS = ["Qui som?", "Programació", "Arxiu Patufets", "Reserva i pagament"]

  teardown { on_a_computer }

  test "on a computer the menu has its seven entries in order, between the logo and the languages" do
    visit root_path

    within("header") do
      assert_equal MENU.map(&:upcase), all("nav > ul > li").map(&:text)
      assert_no_button "Obre el menú"
      lefts = [find("img[alt='Casal Català Tokyo']"), *all("nav > ul > li"), find_button("Idioma: Català")].map { it.native.rect.x }
      assert_equal lefts.sort, lefts
      assert_equal 1, all("nav > ul > li").map { it.native.rect.y }.uniq.size
    end
    assert_no_sideways_scroll
  end

  test "a mouse opens the four entries of Patufets by pointing, and a click leaves them open" do
    visit root_path
    assert_no_text PATUFETS.last

    find_button("Patufets").hover
    assert_patufets_open
    find_button("Patufets").click
    assert_patufets_open

    find("h1").hover
    assert_no_text PATUFETS.last
  end

  test "Escape closes the entries of Patufets that a mouse opened, wherever the keyboard is" do
    visit root_path
    find_button("Patufets").hover
    assert_patufets_open
    find("body").send_keys :escape

    assert_no_text PATUFETS.last
    assert_equal "body", page.active_element.tag_name
  end

  test "the keyboard opens and closes the entries of Patufets" do
    visit root_path
    button = find_button("Patufets")

    button.send_keys :enter
    assert_patufets_open
    button.send_keys :escape
    assert_no_text PATUFETS.last
    assert_equal "PATUFETS", page.active_element.text

    button.send_keys :space
    assert_patufets_open
    page.active_element.send_keys %i[shift tab]
    assert_no_text PATUFETS.last
  end

  test "a finger opens the entries of Patufets and closes them" do
    visit root_path

    touch find_button("Patufets")
    assert_patufets_open
    touch find_button("Patufets")
    assert_no_text PATUFETS.last

    touch find_button("Patufets")
    assert_patufets_open
    # Safari on a phone sends no click from what is not a link or a button.
    press = page.driver.browser.action(devices: [finger]).move_to(find("h1").native).pointer_down(:left)
    press.perform
    assert_no_text PATUFETS.last
    # Lifted in another way, the finger makes the next tap in this browser get lost.
    press.release_actions
  end

  test "on a phone the button opens the same entries and the languages" do
    on_a_phone
    visit root_path
    assert_no_selector "header nav"
    logo, button = find("header img").native.rect, find_button("Obre el menú").native.rect
    assert_in_delta width / 2, logo.x + logo.width / 2, 1
    assert_operator button.x, :>, width * 0.8

    touch find_button("Obre el menú")
    within "dialog" do
      assert_equal MENU.map(&:upcase), all("nav > ul > li").map(&:text)
      touch find_button("Patufets")
      assert_patufets_open
      touch find_button("Idioma: Català")
      assert_link "JA"
    end

    touch find_button("Tanca el menú")
    assert_no_selector "dialog"
    assert_no_sideways_scroll
  end

  test "the menu of a phone closes with a tap outside it, with Escape, and when the screen grows" do
    on_a_phone
    visit root_path

    [-> { page.driver.browser.action(devices: [finger]).move_to_location(10, 400).pointer_down(:left).pointer_up(:left).perform },
      -> { page.active_element.send_keys :escape },
      -> { on_a_computer }].each do |close|
      click_on "Obre el menú"
      assert_selector "dialog"
      close.call
      assert_no_selector "dialog[open]", visible: :all
    end
  end

  test "a tap on an empty place of the menu of a phone leaves it open" do
    on_a_phone
    visit root_path
    click_on "Obre el menú"
    # A phone says that its size changes also when it hides the bar with the address.
    execute_script "window.dispatchEvent(new Event('resize'))"
    panel = find("dialog").native.rect
    page.driver.browser.action(devices: [finger]).move_to_location((panel.x + 8).to_i, (panel.y + panel.height - 8).to_i).pointer_down(:left).pointer_up(:left).perform

    assert_selector "dialog[open]"
    page.active_element.send_keys :escape
    assert_no_selector "dialog[open]", visible: :all
  end

  test "a list that was open is closed after going back" do
    visit root_path
    click_on "Idioma: Català"
    click_on "JA"
    assert_selector "h1", text: "東京カタルーニャ会"
    page.go_back

    assert_selector "h1", text: /comunitat catalana/i
    assert_no_link "JA"
  end

  test "the menu of a phone that was open is closed after going back" do
    on_a_phone
    visit root_path
    click_on "Obre el menú"
    within("dialog") { click_on "Idioma: Català" }
    click_on "JA"
    assert_selector "h1", text: "東京カタルーニャ会"
    page.go_back

    assert_selector "h1", text: /comunitat catalana/i
    assert_no_selector "dialog[open]", visible: :all
  end

  test "Escape closes the languages of a phone before the menu they are in" do
    on_a_phone
    visit root_path
    click_on "Obre el menú"
    click_on "Idioma: Català"
    assert_link "JA"

    find_link("JA").send_keys :escape
    assert_no_link "JA"
    assert_equal "CA", page.active_element.text
    assert_selector "dialog[open]"
  end

  test "the languages of a phone stay open when the panel around them gets the focus" do
    on_a_phone
    visit root_path
    click_on "Obre el menú"
    click_on "Idioma: Català"
    page.execute_script "const panel = document.querySelector('dialog'); panel.tabIndex = -1; panel.focus()"
    assert_equal "dialog", page.active_element.tag_name

    click_on "JA"
    assert_current_path "/ja"
  end

  test "on a computer a mouse and the keyboard open the groups of the workspace" do
    open_as_member gestio_posts_path do
      assert_no_button "Obre el menú"
      assert_no_link "Glossari"
      find_button("Configuració").hover
      assert_link "Glossari"
      find("header a", match: :first).hover
      assert_no_link "Glossari"

      find_button("Configuració").send_keys :enter
      assert_link "Glossari"
      page.active_element.send_keys :tab
      assert_equal "El meu compte", page.active_element.text
      page.active_element.send_keys :escape
      assert_no_link "Glossari"
      assert_equal "Configuració", page.active_element.text
      page.active_element.send_keys :enter
      click_on "Glossari"
      assert_current_path gestio_glossary_entries_path
    end
  end

  test "on a phone one button opens the menu of the workspace, at the group of the open page" do
    on_a_phone
    open_as_member gestio_posts_path do
      assert_no_selector "header nav"
      assert_operator find("header").native.rect.height, :<, 90
      touch find_button("Obre el menú")
      within "dialog" do
        assert_equal ["Missatges", "Activitats", "Diners", "Persones", "La web", "Pàgines", "Notícies", "Menú", "Correccions", "La web antiga", "Textos legals", "Fotos", "Fotos per mirar", "Fotos retirades", "Fitxers", "Configuració"], all("li > a, li > button").map(&:text)
        touch find_button("Configuració")
        touch find_link("Incidències")
      end
      assert_current_path gestio_incidents_path
      assert_no_selector "dialog"

      click_on "Obre el menú"
      assert_selector "dialog"
      on_a_computer
      assert_no_selector "dialog[open]", visible: :all
    end
  end

  test "the language switch leads to the same page in the other language, and links stay in it" do
    visit root_path(locale: "ja")
    assert_selector "h1", text: "東京カタルーニャ会"
    assert_equal root_path(locale: "ja"), URI(find_link("ホーム")[:href]).path

    click_on "言語：日本語"
    click_on "CA"
    assert_selector "h1", text: /comunitat catalana/i
    assert_equal "/", page.current_path

    click_on "Idioma: Català"
    click_on "JA"
    assert_selector "h1", text: "東京カタルーニャ会"
    assert_equal "/ja", page.current_path
  end

  test "every text can be read on its background, with the menus open too" do
    [root_path, root_path(locale: "ja"), "/ja/blog/taller-de-cuina", posts_page_path(page: 2), *error_pages].each do |path|
      visit path
      assert_readable
    end
    on_pages_for_signing_in { assert_readable }
    pages_of_a_member.each { |path| open_as_member(path) { assert_readable } }

    open_as_member gestio_posts_path do
      find_button("La web").hover
      assert_includes assert_readable, "Fitxers"
    end

    visit root_path
    find_button("Patufets").hover
    assert_includes assert_readable, "Programació"
    click_on "Idioma: Català"
    assert_includes assert_readable, "JA"

    on_a_phone
    visit root_path
    click_on "Obre el menú"
    within("dialog") { click_on "Patufets" }
    assert_includes assert_readable, "Programació"
  end

  test "the frame around what the keyboard is on can be seen everywhere" do
    [root_path, posts_path, *error_pages].each do |path|
      visit path
      assert_frames_seen
    end
    on_pages_for_signing_in { assert_frames_seen }
    pages_of_a_member.each { |path| open_as_member(path) { assert_frames_seen } }
  end

  test "a text that is hard to read is noticed" do
    visit root_path
    execute_script "document.querySelector('h1').style.color = '#a0a09f'"

    assert_raises(Minitest::Assertion) { assert_readable }
  end

  test "Raleway comes from our own address, with every Catalan letter" do
    visit root_path

    # A letter that Raleway lacks takes the width of the font that comes after it.
    letters = "AÀBCÇDEÉÈFGHIÍÏJKLMNOÓÒPQRSTUÚÜVWXYZaàbcçdeéèfghiíïjklmnoóòpqrstuúüvwxyz·’«»"
    script = "const c = document.createElement('canvas').getContext('2d'); const w = (l, f) => { c.font = '40px Raleway, ' + f; return c.measureText(l).width }; return [...arguments[0]].filter(l => w(l, 'monospace') !== w(l, 'serif')).join('')"
    assert_equal "λ", execute_script(script, "#{letters}λ")
    assert_equal "loaded", evaluate_script("[...document.fonts].find(font => font.family === 'Raleway').status")
    assert evaluate_script("performance.getEntriesByType('resource').some(entry => entry.name.includes('/raleway'))")
    assert evaluate_script("performance.getEntriesByType('resource').every(entry => new URL(entry.name).origin === location.origin)")
  end

  test "the workspace and the pages for signing in fit a phone" do
    on_a_phone
    on_pages_for_signing_in { assert_no_sideways_scroll }
    pages_of_a_member.each { |path| open_as_member(path) { assert_no_sideways_scroll } }
  end

  test "an error page has its look, both languages and links, and asks the application for nothing" do
    visit "/404.html"

    assert_equal "rgb(226, 28, 33)", evaluate_script("getComputedStyle(document.querySelector('h1'), '::before').backgroundColor")
    assert_link "Inici"
    assert_link "ホーム"
    assert_empty evaluate_script("performance.getEntriesByType('resource').map(entry => new URL(entry.name).pathname)") - ["/favicon.ico"]
    on_a_phone
    assert_no_sideways_scroll
  end

  private

  def error_pages = Rails.root.glob("public/*.html").map { "/#{it.basename}" }

  def pages_of_a_member = [account_path, account_path(locale: "ja"), new_passkey_path, gestio_root_path, gestio_parts_path, gestio_incidents_path, gestio_members_path,
    gestio_pages_path, gestio_page_text_path(pages(:about), "ca"), gestio_post_text_path(posts(:calcotada), "ja"), gestio_post_text_editions_path(posts(:calcotada), "ca"),
    gestio_menu_entries_path, new_gestio_menu_entry_path(area: "menu")]

  def on_pages_for_signing_in
    visit access_link_path(secret: AccessCode.ask("anna@example.com").secret)
    assert_button "Entra"
    yield
    visit sign_in_path
    assert_button "Envia'm un codi"
    assert_button "Entra amb una clau d'accés"
    yield
    fill_in "Adreça electrònica", with: "anna@example.com"
    click_on "Envia'm un codi"
    assert_field "Codi de sis xifres"
    yield
  end

  # Without a session each of them shows the form for signing in.
  def open_as_member(path)
    @_signed_in ||= sign_in(members(:anna)).tap { leave_incident }
    visit path
    assert_current_path path
    assert_selector "h1"
    # Shown only once the browser has said that it has passkeys.
    assert_button "Afegeix una clau d'accés" if path == new_passkey_path
    assert_button "Torna-ho a provar" if path == gestio_incidents_path
    yield
  end

  def leave_incident
    reason = ApplicationGateway::Refused.new("https://cloudflare.example/#{"a" * 80}: 403 no permission")
    Incident.leave reason, key: "purge", kind: "edge_request", job: UnfinishedWorkJob.new.serialize
  end

  def assert_frames_seen
    frames = page.execute_script(Contrast::FRAMES)
    assert_not_empty frames
    assert_empty frames.select { |_, contrast| contrast < 3 }, current_url
  end

  def assert_patufets_open
    PATUFETS.each { assert_text it }
    assert_equal PATUFETS, all("header li li", text: /./).map(&:text)
  end

  # Chrome's window has a smallest width, and a phone is narrower.
  def on_a_phone = page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)

  def on_a_computer = page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  def width = evaluate_script("document.documentElement.clientWidth")
  def finger = @_finger ||= Selenium::WebDriver::Interactions.pointer(:touch, name: "finger")
  def touch(element) = page.driver.browser.action(devices: [finger]).move_to(element.native).pointer_down(:left).pointer_up(:left).perform
  def assert_no_sideways_scroll = assert_operator(evaluate_script("document.documentElement.scrollWidth"), :<=, width)
end
