require "application_system_test_case"
require "support/forgery_protection"

class EditorTest < ApplicationSystemTestCase
  include ForgeryProtection

  setup do
    @post = posts(:calcotada)
    # A change is saved after two seconds.
    Capybara.default_max_wait_time = 6
    sign_in members(:anna)
    # Narrow enough to show one language at a time.
    resize 1000
  end

  teardown do
    Capybara.default_max_wait_time = 2
    network
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
    resize 1280
  end

  test "whoever moves to another field while the answer of a save comes in stays there" do
    visit gestio_post_text_path(posts(:calcotada), "ca")
    find("#title-ca")
    focused = evaluate_async_script <<~JS
      const done = arguments[0]
      document.querySelector("[name='record[author]']").focus()
      Turbo.renderStreamMessage('<turbo-stream action="update" target="tab-states-ca"><template>Arribat</template></turbo-stream>')
      document.querySelector("#title-ca").focus()
      requestAnimationFrame(() => requestAnimationFrame(() => setTimeout(() => done(document.activeElement.id))))
    JS
    assert_equal "title-ca", focused
    assert_selector "#tab-states-ca", text: "Arribat", visible: :all
  end

  test "a member writes a post, publishes it in both languages, and finds it on the site" do
    visit gestio_posts_path
    fill_in "Títol d'una notícia nova", with: "Festa de tardor"
    click_on "Crea la notícia"
    write "Portem castanyes."
    click_on "Publica"
    assert_text "Publicat. A la web es veurà d'aquí a uns segons."

    click_link "Japonès"
    assert_text "Aquí hi ha una còpia del text en Català"
    assert_editor "Portem castanyes."
    fill_in "Títol", with: "秋祭り"
    click_on "Publica"
    assert_text "Publicat. A la web es veurà d'aquí a uns segons."

    visit "/blog/festa-de-tardor"
    assert_selector "h1", text: "Festa de tardor"
    assert_text "Portem castanyes."
    visit "/ja/blog/festa-de-tardor"
    assert_selector "h1", text: "秋祭り"
  end

  test "opening a text saves nothing, and what is written is saved by itself" do
    open_editor
    # Longer than the wait before it saves.
    sleep 3
    assert_no_selector "form[data-autosave-state-value]"
    assert_nil @post.reload.draft_edition("ca")

    write " I gana."
    assert_text "Esborrany desat"
    assert_equal ["Porta un davantal. I gana."], draft_texts
    write " Molta."
    wait_until { draft_texts == ["Porta un davantal. I gana. Molta."] }
  end

  test "what was just written is saved before another page opens" do
    open_editor
    fill_in "Títol", with: "Calçotada nova"
    open_from_menu "La web", "Notícies"

    # Found by its words. A title is on both pages, and Chrome fails when it is read during the change.
    assert_link "Calçotada nova"
    assert_current_path gestio_posts_path
  end

  test "what was just written is saved when the tab is left" do
    open_editor
    fill_in "Títol", with: "Calçotada nova"
    execute_script "Object.defineProperty(document, 'hidden', { value: true }); document.dispatchEvent(new Event('visibilitychange'))"

    assert_text "Esborrany desat", wait: 1.5
    assert_equal "Calçotada nova", @post.reload.draft_edition("ca").title
  end

  test "going back is left to the browser, which warns, and what was just written is saved" do
    visit gestio_post_text_path(@post, "ja")
    execute_script "window.opened = 'ja'"
    click_link "Català"
    assert_field "Títol", with: "Calçotada"
    assert_nil evaluate_script("window.opened")
    fill_in "Títol", with: "Calçotada nova"
    assert closing_warns?
    page.go_back

    assert_current_path gestio_post_text_path(@post, "ja")
    wait_until { draft&.title == "Calçotada nova" }
  end

  test "Enter in the title saves and does not publish" do
    open_editor
    fill_in("Títol", with: "Calçotada nova").send_keys :enter

    assert_text "Esborrany desat"
    assert_equal ["Calçotada nova", "Calçotada"], [draft.title, @post.reload.live_edition("ca").title]

    visit gestio_post_text_path(@post, "ja")
    assert_button "Ja està al dia"
    fill_in("Títol", with: "新しい").send_keys :enter
    assert_text "Esborrany desat"
    assert_button "Ja està al dia"
  end

  test "a save without the editor of the text is refused, and nothing is emptied" do
    without_the_editor do
      visit gestio_post_text_path(@post, "ca")
      fill_in "Títol", with: "Sense editor"
      click_on "Publica"

      assert_text "No s'ha pogut desar"
      assert_nil draft
      assert_equal ["Calçotada", "Porta un davantal."], @post.reload.live_edition("ca").then { [it.title, it.blocks.first.body.to_plain_text] }
    end
  end

  test "Publica before the editor of the text has started waits for it" do
    hold_the_editor do
      visit gestio_post_text_path(@post, "ca")
      click_on "Publica"
      assert_selector "form[inert]"
      execute_script "startTheEditor()"

      assert_text "Publicat. A la web es veurà d'aquí a uns segons."
      assert_equal "Porta un davantal.", @post.reload.live_edition("ca").blocks.first.body.to_plain_text
    end
  end

  test "a title written before the editor of the text has started is saved once it has" do
    hold_the_editor do
      visit gestio_post_text_path(@post, "ca")
      fill_in("Títol", with: "Sense esperar").send_keys :enter
      assert_text "S'està desant"
      execute_script "startTheEditor()"

      assert_text "Esborrany desat"
      assert_equal ["Sense esperar", ["Porta un davantal."]], [draft.title, draft_texts]
    end
  end

  test "when the editor of the text cannot be loaded Publica says so, and the text can still be withdrawn" do
    without_the_editor do
      visit gestio_post_text_path(@post, "ca")
      click_on "Publica"
      assert_text "No s'ha pogut fer."
      assert_no_selector "form[inert]"

      accept_confirm { click_on "Retira de la web" }
      assert_text "El text s'ha retirat de la web."
      assert_nil @post.reload.live_edition("ca")
    end
  end

  test "Publica without a connection leaves the text to be written, and publishes nothing" do
    open_editor
    network offline: true
    fill_in "Títol", with: "Sense línia"
    click_on "Publica"

    assert_text "No s'ha pogut desar"
    assert_no_selector "form[inert]"
    assert_equal "Calçotada", @post.reload.live_edition("ca").title
  end

  test "what was just written is given up with the draft, and a no leaves it" do
    open_editor
    fill_in "Títol", with: "Una"
    assert_text "Esborrany desat"
    fill_in "Títol", with: "Una i dues"
    dismiss_confirm { click_on "Descarta l'esborrany" }
    assert_no_selector "form[inert]"
    assert_field "Títol", with: "Una i dues"

    fill_in "Títol", with: "Una i tres"
    accept_confirm { click_on "Descarta l'esborrany" }
    assert_field "Títol", with: "Calçotada"
    assert_nil draft
  end

  test "the draft is given up after the saves that were waiting" do
    open_editor
    slow_down
    fill_in "Títol", with: "Una"
    assert_text "S'està desant"
    execute_script "document.getElementById('text-ca').dataset.autosaveDelayValue = 60000"
    network
    assert_button "Descarta l'esborrany"
    slow_down
    fill_in "Títol", with: "Una i dues"
    click_on "Desa l'esborrany"
    fill_in "Títol", with: "Una i tres"
    accept_confirm do
      click_on "Descarta l'esborrany"
      network
    end

    assert_field "Títol", with: "Calçotada"
    assert_nil draft
  end

  test "the last words are saved before a translation is marked as up to date, and before a text is withdrawn" do
    @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: members(:bernat), title: "Calçotada nova", blocks: [])
    visit gestio_post_text_path(@post, "ja")
    fill_in "Títol", with: "新しい"
    click_on "Ja està al dia"
    assert_text "Marcat com a posat al dia."
    assert_field "Títol", with: "新しい"

    fill_in "Títol", with: "もっと新しい"
    accept_confirm { click_on "Retira de la web" }
    assert_text "El text s'ha retirat de la web."
    assert_field "Títol", with: "もっと新しい"
    assert_nil @post.reload.live_edition("ja")
  end

  test "a text that is not withdrawn because it changed can still be written" do
    @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: members(:bernat), title: "Esborrany", blocks: [])
    visit gestio_post_text_path(@post, "ca")
    assert_button "Retira de la web"
    @post.withdraw "ca", seen: editions(:calcotada_ca).mark
    accept_confirm { click_on "Retira de la web" }
    assert_text "No s'ha retirat"
    assert_no_text "No s'ha pogut desar"

    fill_in "Títol", with: "Encara s'escriu"
    assert_text "Esborrany desat"
    assert_equal "Encara s'escriu", draft.title
  end

  test "a change that is taken back after a failure is saved too, because the first may have arrived" do
    open_editor
    execute_script "document.getElementById('text-ca').dataset.autosaveRetryDelayValue = 500"
    network offline: true
    fill_in "Títol", with: "Una"
    assert_text "No s'ha pogut desar"
    fill_in "Títol", with: "Calçotada"
    network

    assert_no_text "No s'ha pogut desar"
    assert_text "Publicat el"
    assert_not closing_warns?
  end

  test "an answer that breaks off in the middle is asked for again" do
    open_editor
    execute_script <<~JS
      document.getElementById('text-ca').dataset.autosaveRetryDelayValue = 500
      const real = window.fetch
      window.fetch = async (...request) => {
        const response = await real(...request)
        window.fetch = real
        response.text = () => Promise.reject(new TypeError('network error'))
        return response
      }
    JS
    fill_in "Títol", with: "Calçotada nova"

    assert_text "Esborrany desat"
    assert_equal "Calçotada nova", draft.title
  end

  test "another button does nothing while Publica waits" do
    open_editor
    slow_down
    fill_in "Títol", with: "Calçotada nova"
    click_on "Publica"
    click_on "Retira de la web"
    click_on "Duplica"
    network

    assert_text "Publicat. A la web es veurà d'aquí a uns segons."
    assert_equal "Calçotada nova", @post.reload.live_edition("ca").title
    assert_current_path gestio_post_text_path(@post, "ca")
  end

  test "a save that fails after its page is gone is not tried again" do
    open_editor
    execute_script <<~JS
      document.getElementById('text-ca').dataset.autosaveRetryDelayValue = 100
      window.tries = 0
      window.fetch = async () => {
        window.tries++
        await new Promise(resolve => setTimeout(resolve, 500))
        return new Response('', { status: 500 })
      }
    JS
    fill_in "Títol", with: "Calçotada nova"
    assert_text "S'està desant"
    execute_script "document.getElementById('text-ca').remove()"
    sleep 1.5

    assert_equal 1, evaluate_script("window.tries")
  end

  test "a copy has what was just written" do
    open_editor
    slow_down
    fill_in "Títol", with: "Calçotada nova"
    click_on "Duplica"
    assert_selector "form[inert] button", text: "Duplica"
    network

    assert_no_current_path gestio_post_text_path(@post, "ca")
    assert_field "Títol", with: "Calçotada nova"
  end

  test "the settings are saved next to the text, which stays as it is" do
    open_editor
    execute_script "window.opened = true"
    fill_in "Autor", with: "Bernat Prova"
    within("#settings") { click_on "Desa" }

    assert_selector "#settings [role=status]"
    assert_equal "Bernat Prova", @post.reload.author
    assert evaluate_script("window.opened")
    visit gestio_post_text_path(@post, "ca")
    assert_no_selector "[role=status]"
  end

  test "whoever signed in again in another tab saves and publishes from this one" do
    protect_from_forgery do
      open_editor
      stale = -> { execute_script "document.querySelector('meta[name=csrf-token]').content = 'old'; document.querySelector('#text-ca [name=authenticity_token]').value = 'old'" }
      stale.call
      fill_in "Títol", with: "Calçotada nova"
      assert_text "Esborrany desat"
      stale.call
      click_on "Publica"
      assert_text "Publicat. A la web es veurà d'aquí a uns segons."
    end
    assert_equal "Calçotada nova", @post.reload.live_edition("ca").title
  end

  test "whoever signed out is told once, and what was written is saved on coming back" do
    open_editor
    execute_script "document.getElementById('text-ca').dataset.autosaveRetryDelayValue = 200"
    sessions = Session.all.map(&:attributes)
    Session.delete_all
    fill_in "Títol", with: "Calçotada nova"
    assert_text "la sessió s'ha tancat"
    assert_no_text "No s'ha pogut desar"
    sleep 1
    assert_equal 1, evaluate_script("performance.getEntriesByType('resource').filter(({ name }) => name === document.getElementById('text-ca').action).length")
    assert closing_warns?

    Session.insert_all sessions
    execute_script "document.dispatchEvent(new Event('visibilitychange'))"
    assert_text "Esborrany desat"
    assert_equal "Calçotada nova", draft.title
  end

  test "whoever presses Publica signed out, without a change, is told so, and not any more on coming back" do
    open_editor
    sessions = Session.all.map(&:attributes)
    Session.delete_all
    click_on "Publica"
    assert_text "No s'ha pogut fer: la sessió s'ha tancat"

    # The connection fails the first time.
    execute_script "window.real = window.fetch; window.fetch = async () => { window.asked = true; throw new TypeError() }; document.dispatchEvent(new Event('visibilitychange'))"
    wait_until { evaluate_script("window.asked") }
    assert_no_text "Torna-ho a provar"
    assert_text "la sessió s'ha tancat"

    Session.insert_all sessions
    execute_script "window.fetch = window.real; document.dispatchEvent(new Event('visibilitychange'))"
    assert_text "Publicat el"
    assert_no_text "la sessió s'ha tancat"
    assert_nil draft
  end

  test "Publica waits for the save that is running, and nothing written before is lost" do
    open_editor
    slow_down
    fill_in "Títol", with: "Una"
    assert_text "S'està desant"
    fill_in "Títol", with: "Una i dues"
    click_on "Publica"
    network

    assert_text "Publicat. A la web es veurà d'aquí a uns segons."
    assert_equal "Una i dues", @post.reload.live_edition("ca").title
  end

  test "what is written during a save before leaving is saved too" do
    open_editor
    slow_down
    fill_in "Títol", with: "Una"
    open_from_menu "La web", "Notícies"
    assert_text "S'està desant"
    fill_in "Títol", with: "Una i dues"
    network

    assert_current_path gestio_posts_path
    assert_equal "Una i dues", draft.title
  end

  test "what is written during a slow save is saved after it" do
    open_editor
    network latency: 4000
    fill_in "Títol", with: "Una"
    assert_text "S'està desant"
    fill_in "Títol", with: "Una i dues"

    wait_until(20) { draft&.title == "Una i dues" }
  end

  test "a block added during a save does not stop it" do
    open_editor
    slow_down
    fill_in "Títol", with: "Una"
    assert_text "S'està desant"
    click_on "Afegeix un text"

    assert_selector "lexxy-editor", count: 2
    wait_until { draft&.blocks&.size == 2 }
    assert_text "Esborrany desat"
  end

  test "without a connection the text stays, the tab warns, and it is saved once there is one" do
    open_editor
    execute_script "document.getElementById('text-ca').dataset.autosaveRetryDelayValue = 500"
    network offline: true
    fill_in "Títol", with: "Sense línia"
    assert_text "No s'ha pogut desar"
    assert_field "Títol", with: "Sense línia"
    assert closing_warns?

    network offline: false
    assert_text "Esborrany desat"
    assert_equal "Sense línia", draft.title
    assert_not closing_warns?
  end

  test "an answer that is a page of an error does not take the place of the text" do
    open_editor
    execute_script "document.getElementById('text-ca').querySelector('[formaction]').setAttribute('formaction', '/404.html')"
    click_on "Publica"

    assert_text "No s'ha pogut fer. El text està desat."
    assert_editor "Porta un davantal."
    assert_no_selector "form[inert]"
  end

  test "a text that somebody else changed is not overwritten, and stays on the screen" do
    open_editor
    @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: members(:bernat), title: "Del Bernat", blocks: [])
    fill_in "Títol", with: "De l'Anna"

    assert_text "Bernat Prova ha canviat o publicat aquest text"
    assert_field "Títol", with: "De l'Anna"
    assert_equal "Del Bernat", @post.reload.draft_edition("ca").title
    dismiss_confirm { open_from_menu "La web", "Notícies" }
    assert_field "Títol", with: "De l'Anna"
  end

  test "blocks are added, moved, hidden, deleted and put back, and keep their text" do
    open_editor
    click_on "Afegeix un text"
    assert_selector "lexxy-editor", count: 2
    write "Segon.", in_block: 1

    within(blocks.last) { find_button("Puja el bloc").send_keys :enter }
    wait_until { draft_texts == ["Segon.", "Porta un davantal."] }
    assert_equal "Puja el bloc", page.active_element["aria-label"]
    assert_editor "Segon.", 0

    within(blocks.first) { check "Amagat" }
    wait_until { draft&.blocks&.first&.hidden }

    within(blocks.last) { click_on "Esborra" }
    wait_until { draft_texts == ["Segon."] }
    find("[data-removable-target=undo]").click
    wait_until { draft_texts == ["Segon.", "Porta un davantal."] }
    assert_editor "Porta un davantal.", 1

    within(blocks.first) { click_on "Baixa el bloc" }
    wait_until { draft_texts == ["Porta un davantal.", "Segon."] }
  end

  test "on a phone a finger moves a block, and nothing is wider than the screen" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    open_editor
    click_on "Afegeix un text"
    write "Segon.", in_block: 1
    button = within(blocks.last) { find_button "Puja el bloc" }
    execute_script "arguments[0].scrollIntoView({ block: 'center' })", button
    finger = Selenium::WebDriver::Interactions.pointer(:touch, name: "finger")
    page.driver.browser.action(devices: [finger]).move_to(button.native).pointer_down(:left).pointer_up(:left).perform

    wait_until { draft_texts == ["Segon.", "Porta un davantal."] }
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 390
  end

  test "on a phone the menu does not cover the reason why the page stays" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    open_editor
    network offline: true
    fill_in "Títol", with: "Sense línia"
    click_on "Obre el menú"
    within("dialog") { click_on "Fotos" }

    assert_text "No s'ha pogut desar"
    assert_no_selector "dialog[open]", visible: :all
    assert_field "Títol", with: "Sense línia"
  end

  test "the bar makes headings, lists, links and tables that visitors see, and its words are Catalan" do
    open_editor
    click_on "Afegeix un text"
    write "Programa", in_block: 1
    within(blocks.last) do
      click_on "Títol"
      find(".lexxy-editor__content").send_keys :enter, "Un enllaç"
      find(".lexxy-editor__content").send_keys(*[%i[shift left]] * 6)
      click_on "Enllaç"
      find("[aria-label='Adreça de l\\'enllaç']").set("https://example.com/calçots")
      click_on "Posa l'enllaç"
      find(".lexxy-editor__content").send_keys :end
      click_on "Taula"
      find("td", match: :first).click
      assert_selector "button[aria-label='Esborra la taula']"
    end
    click_on "Publica"
    assert_text "Publicat. A la web es veurà d'aquí a uns segons."

    visit @post.path
    assert_selector "article h2", text: "Programa"
    assert_link "enllaç", href: "https://example.com/calçots"
    assert_selector "article table"
  end

  test "a missing title is said next to it, and the text is not lost" do
    open_editor
    fill_in "Títol", with: ""
    write " Més."
    click_on "Publica"

    assert_selector "#title-errors-ca", text: "no pot estar en blanc"
    assert_editor "Porta un davantal. Més."
    assert_equal ["Porta un davantal. Més."], draft_texts
  end

  private

  def open_editor
    visit gestio_post_text_path(@post, "ca")
    assert_editor "Porta un davantal."
  end

  def resize(width) = page.current_window.resize_to(width, 900)

  def network(offline: false, latency: 0)
    page.driver.browser.network_conditions = {offline:, latency:, throughput: -1}
  end

  def closing_warns? = evaluate_script("!window.dispatchEvent(new Event('beforeunload', { cancelable: true }))")

  def slow_down = network(latency: 1500)

  def without_the_editor
    page.driver.browser.execute_cdp "Network.enable"
    page.driver.browser.execute_cdp "Network.setBlockedURLs", urls: ["*lexxy.min*"]
    yield
  ensure
    page.driver.browser.execute_cdp "Network.setBlockedURLs", urls: []
  end

  # It starts when the page calls startTheEditor().
  def hold_the_editor
    held = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      const define = customElements.define.bind(customElements)
      const started = new Promise(resolve => { window.startTheEditor = resolve })
      customElements.define = (name, ...element) => name.startsWith('lexxy-') ? started.then(() => define(name, ...element)) : define(name, ...element)
    JS
    yield
  ensure
    page.driver.browser.execute_cdp "Page.removeScriptToEvaluateOnNewDocument", identifier: held.fetch("identifier")
  end

  def blocks = all("#blocks-ca > section", minimum: 1)
  def assert_editor(text, place = 0) = assert_equal(text, all("lexxy-editor .lexxy-editor__content[contenteditable=true]", minimum: place + 1)[place].text)

  def write(text, in_block: 0)
    area = all("lexxy-editor .lexxy-editor__content[contenteditable=true]", minimum: in_block + 1)[in_block]
    area.click
    area.send_keys %i[control end], text
  end

  def draft = Post.find(@post.id).draft_edition("ca")
  def draft_texts = draft&.blocks&.map { it.body.to_plain_text }

  def wait_until(seconds = 6)
    (seconds * 5).times { yield ? (return assert(true)) : sleep(0.2) }
    flunk "It did not happen: #{draft_texts.inspect}"
  end
end
