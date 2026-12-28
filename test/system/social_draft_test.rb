require "application_system_test_case"
require "support/sample_photos"

class SocialDraftSystemTest < ApplicationSystemTestCase
  include ActionView::RecordIdentifier
  include SamplePhotos

  setup do
    PhotoRefusal.delete_all
    Child.update_all photos_allowed: true
    @post = social_posts(:chestnuts)
    @draft = social_drafts(:chestnuts_x_ca)
    @photo = ready_photo(draw(1200, 1700))
    @post.update! photo_id: @photo.id
    sign_in members(:anna)
    page.driver.browser.execute_cdp("Browser.grantPermissions", permissions: %w[clipboardReadWrite clipboardSanitizedWrite])
    page.current_window.resize_to 390, 844
  end

  teardown do
    page.current_window.resize_to 1280, 900
    # Chrome keeps the script for every page of the tests that follow.
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: @sharing) if @sharing
  end

  test "on a phone, a member copies the text that is on the screen, saves the picture and says that it is posted" do
    sharing_is "undefined"
    visit gestio_activity_social_post_path(@post.activity)
    within_draft do
      click_on "Copia el text"
      assert_text "Copiat"
      assert_equal @draft.words, copied
      fill_in "X en català", with: "Vine a la castanyada!"
      click_on "Copia el text"
      assert_equal "Vine a la castanyada!", copied
      click_on "Ja l'he publicat"
      assert_text "Publicat per Anna Prova"
      assert_text "Vine a la castanyada!"
      assert_no_button "Copia el text"
    end
    assert_equal [true, @photo], @draft.reload.then { [it.posted?, it.photo] }

    {"instagram" => [1080, 1350], "facebook" => [1360, 1700], "x" => [1275, 1700]}.each do |network, size|
      assert_equal size, evaluate_async_script(<<~JS, find("##{network} a", text: "Baixa la imatge")[:href])
        const [address, done] = arguments
        fetch(address).then(answer => answer.blob()).then(createImageBitmap).then(picture => done([picture.width, picture.height]))
      JS
    end
    assert_selector "html[data-asked-to-share='3']"
    assert_no_button "Desa o comparteix la imatge"
  end

  test "saving one text leaves what is being written in another" do
    visit gestio_activity_social_post_path(@post.activity)
    fill_in "Facebook en català", with: "A mig escriure"
    within_draft do
      fill_in "X en català", with: "Vine!"
      click_on "Desa"
      assert_text "5 de 280 caràcters"
      accept_confirm { click_on "Torna al text de l'activitat" }
      assert_field "X en català", with: /Castanyada/
    end
    assert_field "Facebook en català", with: "A mig escriure"
    assert_nil @draft.reload.text
  end

  test "the picture that was on the page is the one that was posted, also after saving, and a proposal does not go over a text that came later" do
    visit gestio_activity_social_post_path(@post.activity)
    @post.update! photo_id: photos(:hill).id
    within_draft do
      fill_in "X en català", with: "Vine!"
      click_on "Desa"
      assert_text "5 de 280 caràcters"
      click_on "Demana un text a l'assistent"
      assert_text "L'assistent està escrivint el text"
      SocialDraft.find(@draft.id).update! text: "El del Bernat"
      perform_enqueued_jobs
      assert_text "Proposta de l'assistent", wait: 8
      click_on "Fes-lo servir"
      assert_text "No s'ha fet"
      assert_field "X en català", with: "El del Bernat"
      click_on "Ja l'he publicat"
      assert_text "Publicat per Anna Prova"
    end
    assert_equal ["El del Bernat", @photo], @draft.reload.then { [it.text, it.photo] }
  end

  test "a phone that can share gets the picture in a button, until somebody refuses" do
    sharing_is "({ files }) => files[0].type === 'image/jpeg'"
    visit gestio_activity_social_post_path(@post.activity)
    %w[instagram facebook x].each do |network|
      scroll_to find("##{network}")
      within("##{network}") { click_on "Desa o comparteix la imatge" }
      assert_title "#{network}.jpg image/jpeg true"
    end
    assert_selector "html[data-asked-to-share='3']"
    scroll_to find("#instagram")

    assert_selector "html[data-instagram='1']"

    # One answer is still on its way when somebody refuses, and arrives after the refusal.
    execute_script "window.held = new Promise(resolve => { window.letGo = resolve })"
    come_back
    assert_selector "html[data-held='true']"
    PhotoRefusal.create! name: "Dolors Prova", source: "message"
    execute_script "window.held = null"
    come_back
    assert_selector "html[data-instagram='2']"
    within("#instagram") { assert_no_button "Desa o comparteix la imatge" }
    execute_script "window.letGo()"
    assert_selector "html[data-instagram='3']"
    within("#instagram") { assert_no_button "Desa o comparteix la imatge" }
    assert_link "Baixa la imatge", minimum: 1

    PhotoRefusal.delete_all
    come_back
    within("#instagram") { assert_button "Desa o comparteix la imatge" }
  end

  test "the assistant writes a proposal while the page waits, and it goes into the text with one click" do
    visit gestio_activity_social_post_path(@post.activity)
    within_draft do
      click_on "Demana un text a l'assistent"
      assert_text "L'assistent està escrivint el text"
      perform_enqueued_jobs
      assert_text "Proposta de l'assistent", wait: 8
      click_on "Fes-lo servir"
      assert_field "X en català", with: /\A\[Catalan\] Castanyada/
      assert_no_text "Proposta de l'assistent"
    end
  end

  private

  def come_back = execute_script("document.dispatchEvent(new Event('visibilitychange'))")

  # What this Chrome can do changes with its version and its system, so the test says it. A button that is not there
  # proves nothing before the page has decided, so the page counts how many pictures have asked, and the answers that
  # each network got. An answer is complete when it is counted: what the page does with it comes before the next look.
  def sharing_is(can_share)
    @sharing = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS).fetch("identifier")
      Object.defineProperty(navigator, 'canShare', {
        get () {
          const { dataset } = document.documentElement
          dataset.askedToShare = Number(dataset.askedToShare ?? 0) + 1
          return #{can_share}
        }
      })
      const nativeFetch = window.fetch
      window.fetch = async (address, ...options) => {
        const network = String(address).match(/imatges[/](\\w+)/)?.[1]
        const response = await nativeFetch(address, ...options)
        if (!network) return response

        const { dataset } = document.documentElement
        const picture = await response.blob()
        response.blob = async () => picture
        if (network === 'instagram' && window.held) {
          const { held } = window
          dataset.held = true
          await held
        }
        dataset[network] = Number(dataset[network] ?? 0) + 1
        return response
      }
      navigator.share = async ({ files }) => { document.title = `${files[0].name} ${files[0].type} ${files[0].size > 1000}` }
    JS
  end

  def within_draft(&) = within("##{dom_id @draft}", &)
  def copied = evaluate_async_script("navigator.clipboard.readText().then(arguments[0])")
end
