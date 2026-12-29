require "application_system_test_case"
require "support/contrast"
require "support/sample_photos"

class BlocksTest < ApplicationSystemTestCase
  include SamplePhotos

  setup do
    @post = posts(:calcotada)
    # A change is saved after two seconds.
    Capybara.default_max_wait_time = 6
    page.current_window.resize_to 1400, 900
    sign_in members(:anna)
  end

  teardown do
    Capybara.default_max_wait_time = 2
    page.current_window.resize_to 1280, 900
  end

  test "a post with a gallery is written in both languages, side by side, and found on the site" do
    visit gestio_posts_path
    fill_in "Títol d'una notícia nova", with: "Festa de tardor"
    click_on "Crea la notícia"
    within_language("Català") do
      click_on "Afegeix una galeria"
      choose_photos "Un cartell groc", "Un turó verd"
      click_on "Publica"
    end
    assert_text "Publicat. A la web es veurà d'aquí a uns segons."

    within_language("Japonès") do
      assert_selector "[data-photo-picker-target=item]", count: 2
      fill_in "Títol", with: "秋祭り"
      click_on "Publica"
      assert_text "Publicat el"
    end

    {"/blog/festa-de-tardor" => "Festa de tardor", "/ja/blog/festa-de-tardor" => "秋祭り"}.each do |path, title|
      visit path
      assert_selector "h1", text: title
      assert_selector "article ul img", count: 2
    end
  end

  test "changing one language marks the other as behind at once, and publishing one keeps what was written in the other" do
    visit gestio_post_text_path(@post, "ca")
    within_language("Català") { fill_in "Títol", with: "Calçotada nova" }
    within_language("Japonès") do
      assert_text "El text en Català ha canviat"
      assert_text "Endarrerit"
      fill_in "Títol", with: "新しい"
    end
    within_language("Català") do
      fill_in "Títol", with: "Calçotada novíssima"
      click_on "Publica"
    end
    assert_text "Publicat. A la web es veurà d'aquí a uns segons."
    assert_equal ["Calçotada novíssima", "新しい"], [saved.live_edition("ca").title, saved.draft_edition("ja").title]

    within_language("Català") { fill_in "Títol", with: "Una altra vegada" }
    within_language("Japonès") { click_on "Ja està al dia" }
    assert_text "Marcat com a posat al dia."
    assert_not saved.newest_edition("ja").outdated?
    assert_equal "Una altra vegada", saved.newest_edition("ca").title
  end

  test "a translation begun from a copy of a text that changed since is behind" do
    @post = posts(:only_catalan)
    visit gestio_post_text_path(@post, "ca")
    within_language("Català") do
      fill_in "Títol", with: "Taller nou"
      assert_text "Esborrany desat"
    end
    within_language("Japonès") do
      fill_in "Títol", with: "料理教室"
      assert_text "Esborrany desat"
      assert_text "El text en Català ha canviat"
      click_on "Ja està al dia"
    end
    assert_text "Marcat com a posat al dia."
    assert_not saved.draft_edition("ja").outdated?
  end

  test "an answer that comes late does not hide that a translation is behind" do
    visit gestio_post_text_path(@post, "ca")
    assert_selector "section[aria-label='Japonès'] [contenteditable=true]"
    assert_no_button "Ja està al dia"
    first_save_answers_late
    within_language("Japonès") { fill_in "Títol", with: "新しい" }
    within_language("Català") { fill_in "Títol", with: "Calçotada nova" }
    wait_until(10) { saved.draft_edition("ca")&.title == "Calçotada nova" && saved.draft_edition("ja")&.title == "新しい" }
    sleep 4
    within_language("Japonès") { assert_button "Ja està al dia" }
  end

  test "a text that waits for the save of the other one is sent when the tab is left" do
    open_with []
    first_save_answers_late
    within_language("Japonès") { fill_in "Títol", with: "新しい" }
    within_language("Català") { fill_in "Títol", with: "Calçotada nova" }
    # Its two seconds are over, and it has its turn after four more.
    sleep 2.5
    assert_equal "Calçotada", saved.draft_edition("ca").title
    execute_script "Object.defineProperty(document, 'hidden', { value: true }); document.dispatchEvent(new Event('visibilitychange'))"
    sleep 0.8

    assert_equal "Calçotada nova", saved.draft_edition("ca").title
  end

  test "what is written in a coloured band can be read" do
    inside = [[{kind: "text", body: '<p><a href="/contacte">Vine</a> <mark>ara</mark></p><table><tbody><tr><th>Hora</th><td>10:00</td></tr></tbody></table>'}, {kind: "list", source: "activities", count: "4"}]]
    draft = @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: nil, title: "Calçotada",
      blocks: %w[yellow navy].map { {kind: "band", title: "Avís", colour: it, columns: inside} })
    draft.publish(by: nil)
    visit "/blog/calcotada"

    colour = ->(element, property = "color") { evaluate_script("getComputedStyle(arguments[0])[arguments[1]]", element, property) }
    black, white = "rgb(0, 0, 0)", "rgb(255, 255, 255)"
    {"yellow" => black, "navy" => white}.each do |band, text|
      within(".band-#{band}") do
        assert_equal [text, text, black, black, black], [find_link("Vine"), find("mark"), first("li a"), first("time"), find("th")].map(&colour)
      end
    end

    first(".band-navy li a").send_keys %i[shift tab]
    assert_equal "Vine", evaluate_script("document.activeElement.textContent")
    assert_equal white, colour.call(evaluate_script("document.activeElement"), "outlineColor")
  end

  test "a text in a section can be read on its colour, and over a photo whatever it shows" do
    bands = Block::Band::COLOURS.product([nil, *Block::Band::STRENGTHS])
    words = {kind: "text", body: '<p>Porteu <a href="/contacte">roba</a> <mark>vella</mark></p>'}
    draft = @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: nil, title: "Calçotada",
      blocks: bands.map { |colour, photo_strength| {kind: "band", title: "Avís", colour:, photo_strength:, photo_id: (photos(:sun).id if photo_strength), columns: [[words]]} })
    draft.publish(by: nil)
    visit "/blog/calcotada"

    contrasts = execute_script(Contrast::MEASURE + <<~JS)
      return [...document.querySelectorAll('.band')].map(band => {
        const picture = band.querySelector('.band-picture')
        const { filter, opacity } = picture ? getComputedStyle(picture) : { filter: 'none', opacity: 0 }
        const brightness = Number(filter.match(/^brightness\\((.+)\\)$/)?.[1] ?? 1)
        const colour = rgba(getComputedStyle(band, '::before').backgroundColor)
        const texts = [...band.querySelectorAll('h2, p, a, mark')].map(text => light(rgba(getComputedStyle(text).color)))
        if (texts.length !== 4) throw new Error(`${texts.length} texts`)
        return Math.min(...[0, 255].flatMap(photo => {
          const behind = light(colour.map(c => photo * brightness * opacity + c * (1 - opacity)))
          return texts.map(text => (Math.max(behind, text) + 0.05) / (Math.min(behind, text) + 0.05))
        }))
      })
    JS
    assert_equal bands.size, contrasts.size
    assert_empty bands.zip(contrasts).select { |_, contrast| contrast < 4.5 }
  end

  test "a black button shows that it has the focus" do
    draft = @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: nil, title: "Calçotada", blocks: [button("Vine").merge(colour: "black")])
    draft.publish(by: nil)
    visit "/blog/calcotada"
    link = find_link("Vine")
    find_link("Totes les notícies").send_keys %i[shift tab]

    assert_equal ["Vine", "3px"], evaluate_script("[document.activeElement.textContent, getComputedStyle(arguments[0]).outlineWidth]", link)
    assert_not_equal "rgb(255, 255, 255)", evaluate_script("getComputedStyle(arguments[0]).outlineColor", link)
  end

  test "both languages are saved before leaving, which happens once" do
    open_with []
    execute_script "sessionStorage.visits = ''; document.addEventListener('turbo:visit', () => { sessionStorage.visits += 'x' })"
    within_language("Japonès") { fill_in "Títol", with: "新しい" }
    within_language("Català") { fill_in "Títol", with: "Calçotada nova" }
    open_from_menu "La web", "Notícies"

    assert_current_path gestio_posts_path
    assert_equal ["Calçotada nova", "新しい"], [saved.draft_edition("ca").title, saved.draft_edition("ja").title]
    sleep 0.5
    assert_equal "x", evaluate_script("sessionStorage.visits")
  end

  test "a translation written next to a new text is not behind" do
    @post = Post.create!.tap { it.move_to "/blog/nova" }
    visit gestio_post_text_path(@post, "ca")
    within_language("Català") do
      fill_in "Títol", with: "Taller nou"
      assert_text "Esborrany desat"
    end
    within_language("Japonès") do
      fill_in "Títol", with: "料理教室"
      assert_text "Esborrany desat"
    end
    within_language("Català") { assert_button "Descarta l'esborrany" }
    assert_equal saved.draft_edition("ca"), saved.draft_edition("ja").source
    assert_not saved.draft_edition("ja").outdated?
  end

  test "a block goes into a column and out of it with the keyboard" do
    open_with [{kind: "columns", count: "2", columns: [[button("Dins")], []]}, button("Fora")]
    within(block("Dins")) { find_button("Baixa el bloc").send_keys :enter }
    wait_until { places == [["columns", [[], ["Dins"], [], []]], "Fora"] }
    # Not into one of the two columns that are not shown.
    within(block("Dins")) { find_button("Baixa el bloc").send_keys :enter }
    wait_until { places == [["columns", [[], [], [], []]], "Dins", "Fora"] }
    assert_equal "Baixa el bloc", page.active_element["aria-label"]
  end

  test "a block is dragged with the mouse to another place, and only where it fits" do
    # High enough for all of them.
    page.current_window.resize_to 1400, 2900
    open_with [{kind: "band", title: "Secció", columns: [[button("Dins")]]}, button("Fora"), {kind: "band", title: "Altra", columns: [[]]}]
    drag handle(block("Fora")), to: block("Dins"), pointer: :mouse
    wait_until { places == [["band", [["Fora", "Dins"]]], ["band", [[]]]] }

    # A section does not go into another. It stays next to it.
    drag handle(find("section[data-kind=band]", match: :first)), to: all("section[data-kind=band]").last, pointer: :mouse, below: true
    wait_until { places == [["band", [[]]], ["band", [["Fora", "Dins"]]]] }

    # Over a place where it could be, and let go outside.
    drag handle(block("Dins")), to: block("Fora"), pointer: :mouse, outside: true
    assert_equal %w[Fora Dins], all("#text-ca section[data-kind=button]", minimum: 2).map { it.find_field("Text").value }
  end

  test "a block is dragged with a finger" do
    page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width: 390, height: 844, deviceScaleFactor: 1, mobile: true)
    open_with [button("Un"), button("Dos")]
    drag handle(block("Dos")), to: block("Un"), pointer: :touch
    wait_until { places == %w[Dos Un] }
    assert_operator evaluate_script("document.documentElement.scrollWidth"), :<=, 390
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end

  test "a column with something in it is not lost when there are fewer" do
    open_with [{kind: "columns", count: "3", columns: [[], [], [button("Tercera")]]}]
    assert_no_text "A la web aquesta columna no es veu"
    assert_no_selector "legend", text: "Columna 4"
    select "Dues", from: "Quants"

    assert_text "A la web aquesta columna no es veu", count: 1
    assert_field "Text", with: "Tercera"
  end

  test "a file is sent from the block and chosen, and a refused one says why" do
    open_with []
    within_language("Català") do
      click_on "Afegeix un fitxer"
      attach_file "O puja'n un de nou:", with_ending(".zip", "PK")
      assert_selector "[role=alert]", text: "no es pot fer servir"
      attach_file "O puja'n un de nou:", with_ending(".pdf", "%PDF-1.4 prova")
      wait_until { saved.draft_edition("ca")&.blocks&.last&.site_file_id == SiteFile.latest.first.id }
      assert_no_selector "[role=alert]"
    end
  end

  test "a block that could not be added is told, and makes no translation of a copy that nobody has touched" do
    @post = posts(:only_catalan)
    visit gestio_post_text_path(@post, "ca")
    assert_selector "section[aria-label='Japonès'] [contenteditable=true]"
    execute_script <<~JS
      const { fetch } = window
      window.fetch = (address, options) => options?.method === 'POST' ? fetch(address, options) : Promise.reject(new TypeError())
    JS
    within_language("Japonès") do
      click_on "Afegeix un botó"
      assert_text "No s'ha pogut fer."
    end
    assert_nil saved.draft_edition("ja")

    within_language("Català") do
      fill_in "Títol", with: "Taller nou"
      click_on "Afegeix un botó"
      assert_text "No s'ha pogut fer."
    end
    assert_equal "Taller nou", saved.draft_edition("ca").title
  end

  test "a file that is sent signed out is not taken, and is after signing in again" do
    open_with []
    within_language("Català") do
      click_on "Afegeix un fitxer"
      wait_until { saved.draft_edition("ca")&.blocks&.size == 1 }
      sessions = Session.all.map(&:attributes)
      Session.delete_all
      attach_file "O puja'n un de nou:", with_ending(".pdf", "%PDF-1.4 prova")
      assert_selector "[role=alert]", text: "No s'ha pogut pujar"
      assert_text "la sessió s'ha tancat"
      assert_equal "", find_field("Fitxer").value

      Session.insert_all sessions
      attach_file "O puja'n un de nou:", with_ending(".pdf", "%PDF-1.4 prova")
      wait_until { saved.draft_edition("ca").blocks.sole.site_file_id == SiteFile.latest.first.id }
    end
  end

  test "publishing one language waits for the file that is on its way in the other" do
    open_with []
    within_language("Japonès") { click_on "Afegeix un fitxer" }
    wait_until { saved.draft_edition("ja")&.blocks&.last&.kind == "file" }
    page.driver.browser.network_conditions = {offline: false, latency: 3000, throughput: -1}
    within_language("Japonès") { attach_file "O puja'n un de nou:", with_ending(".pdf", "%PDF-1.4 prova") }
    assert evaluate_script("!window.dispatchEvent(new Event('beforeunload', { cancelable: true }))")
    open_from_menu "Configuració", "Glossari"
    within_language("Català") { click_on "Publica" }
    within_language("Japonès") { assert_no_text "S'està pujant", wait: 15 }
    assert_nil saved.live_edition("ca").blocks.find { it.kind == "file" }
    assert saved.draft_edition("ca")
    page.driver.browser.network_conditions = {offline: false, latency: 0, throughput: -1}
    wait_until { saved.draft_edition("ja").blocks.last.site_file_id }
  ensure
    page.driver.browser.network_conditions = {offline: false, latency: 0, throughput: -1}
  end

  test "two blocks that are asked for at once both come, in their order" do
    open_with []
    execute_script "document.querySelectorAll('#text-ca [data-action=\"block-list#add\"]').forEach(button => ['Afegeix un botó', 'Afegeix una llista'].includes(button.ariaLabel) && button.click())"
    wait_until { saved.draft_edition("ca")&.blocks&.map(&:kind) == %w[button list] }
  end

  test "a block that arrives while the text is published does not stop the publication" do
    open_with [button("Un")]
    execute_script <<~JS
      const { fetch } = window
      window.fetch = async (...request) => {
        const response = await fetch(...request)
        if (!String(request[0]).includes('/blocs/nou/')) return response

        window.block = 'waits'
        await new Promise(resolve => document.addEventListener('turbo:submit-start', () => setTimeout(resolve), { once: true }))
        setTimeout(() => { window.block = 'came' }, 100)
        return response
      }
    JS
    within_language("Català") { click_on "Afegeix una llista" }
    wait_until { evaluate_script("window.block") == "waits" }
    # The answer to the publication comes after the block, and the next page as fast as any.
    page.driver.browser.network_conditions = {offline: false, latency: 10_000, throughput: -1}
    within_language("Català") { click_on "Publica" }
    wait_until { evaluate_script("window.block") == "came" }
    page.driver.browser.network_conditions = {offline: false, latency: 0, throughput: -1}

    assert_text "Publicat. A la web es veurà d'aquí a uns segons."
    assert_equal %w[button], saved.live_edition("ca").blocks.map(&:kind)
  ensure
    page.driver.browser.network_conditions = {offline: false, latency: 0, throughput: -1}
  end

  test "publishing one language asks first when the other cannot be saved" do
    open_with []
    saved.save_draft("ja", seen: saved.newest_edition("ja").mark, by: nil, title: "別の", blocks: [])
    within_language("Japonès") do
      fill_in "Títol", with: "新しい"
      assert_text "algú ha canviat"
    end
    dismiss_confirm { within_language("Català") { click_on "Publica" } }
    within_language("Català") { fill_in "Títol", with: "Calçotada d'hivern" }
    wait_until { saved.draft_edition("ca")&.title == "Calçotada d'hivern" }

    # The browser of the tests answers its own question by itself.
    execute_script "window.addEventListener('beforeunload', event => { sessionStorage.asked = event.defaultPrevented })"
    accept_confirm { within_language("Català") { click_on "Publica" } }
    assert_text "Publicat. A la web es veurà d'aquí a uns segons."
    assert_equal "Calçotada d'hivern", saved.live_edition("ca").title
    assert_equal "false", evaluate_script("sessionStorage.asked")
  end

  test "a photo that is uploaded from the text leaves the text to be written" do
    open_with [button("Un")]
    within_language("Català") do
      click_on "Afegeix una foto"
      click_on "Tria una foto"
      click_on "Castanyada de prova"
      attach_file "Puja fotos", draw(60, 40)
      click_on "Puja-les"
      assert_selector "[data-photo-picker-target=item]", visible: :all
      click_on "Fet"
      fill_in "Text", with: "Un i mig"
    end
    wait_until { saved.draft_edition("ca")&.blocks&.map(&:kind) == %w[button picture] && saved.draft_edition("ca").blocks.first.label == "Un i mig" }
    assert_equal [albums(:castanyada).photos.sole.id], saved.draft_edition("ca").blocks.last.photo_ids
  end

  test "a video starts in its place when it is asked for" do
    visit "/qui-som"
    assert_no_selector "iframe"
    page.driver.browser.execute_cdp "Network.enable"
    page.driver.browser.execute_cdp "Network.setBlockedURLs", urls: ["*youtube*"]
    click_on "Mira el vídeo"

    assert_selector "iframe[src^='https://www.youtube-nocookie.com/embed/abcdefghijk']"
    assert_current_path "/qui-som"
  ensure
    page.driver.browser.execute_cdp "Network.setBlockedURLs", urls: []
  end

  test "the preview shows what was just written, and a link to it is copied" do
    open_with []
    # A pointer over a link makes Turbo fetch its page.
    within_language("Català") { find_link("Mira com queda").hover }
    sleep 0.5
    find("#title-ca").set "Calçotada d'hivern"
    within_language("Català") { click_on "Mira com queda" }
    assert_selector "h1", text: "Calçotada d'hivern"
    assert_text "Esborrany."
    click_on "Torna a l'editor"

    fill_in "Per a qui és", with: "Dolors"
    click_on "Fes un enllaç"
    assert_text "Ja tens l'enllaç per a Dolors"
    address = find_field("Enllaç per a Dolors", readonly: true).value
    accept_confirm { click_on "Anul·la" }
    assert_text "L'enllaç de Dolors ja no funciona"

    visit address
    assert_no_text "Calçotada d'hivern"
  end

  private

  def button(label) = {kind: "button", label:, link: "/contacte"}
  def saved = Post.find(@post.id)

  def open_with(blocks)
    @post.save_draft("ca", seen: @post.newest_edition("ca").mark, by: nil, title: "Calçotada", blocks:)
    visit gestio_post_text_path(@post, "ca")
    # The editor of the other language has started.
    assert_selector "section[aria-label='Japonès'] [contenteditable=true]", visible: :all
  end

  def block(label) = all("#text-ca section[data-kind=button]").find { it.has_field? "Text", with: label, wait: 0 }
  def handle(block) = block.find("[data-action*=grab]", match: :first)

  def choose_photos(*names)
    click_on "Tria fotos"
    click_on "Dibuixos de prova"
    names.each { check it }
    click_on "Fet"
  end

  def drag(handle, to:, pointer:, below: false, outside: false)
    execute_script "arguments[0].scrollIntoView({ block: 'center' })", to
    device = Selenium::WebDriver::Interactions.pointer(pointer, name: "#{pointer} hand")
    height = to.native.rect.height
    hand = page.driver.browser.action(devices: [device]).move_to(handle.native).pointer_down(:left).move_to(to.native, 0, (below ? 1 : -1) * (height / 2 - 6).to_i)
    hand.move_to_location(5, 5) if outside
    hand.pointer_up(:left).perform
  end

  def first_save_answers_late
    execute_script <<~JS
      const { fetch } = window
      window.fetch = async (...request) => {
        window.fetch = fetch
        const response = await fetch(...request)
        await new Promise(resolve => setTimeout(resolve, 4000))
        return response
      }
    JS
  end

  # As they are saved: a button by its words, and what holds others with a list for each place.
  def places(edition = saved.draft_edition("ca"), blocks = edition.blocks_in)
    blocks.map { |block|
      if block.kind == "button"
        block.label
      else
        [block.kind, Array.new((block.kind == "band") ? 1 : 4) { places edition, block.inside(it) }]
      end
    }
  end

  def wait_until(seconds = 6)
    (seconds * 5).times { yield ? (return assert(true)) : sleep(0.2) }
    flunk "It did not happen: #{places.inspect}"
  end
end
