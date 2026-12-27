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

  teardown { page.current_window.resize_to 1280, 900 }

  test "on a phone, a member copies the text that is on the screen, saves the picture and says that it is posted" do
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
    assert_no_selector "button", text: "Desa o comparteix la imatge"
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

  test "a phone that can share gets the picture in a button" do
    page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: <<~JS)
      navigator.canShare = () => true
      navigator.share = async ({ files }) => { document.title = `${files[0].name} ${files[0].type} ${files[0].size > 1000}` }
    JS
    visit gestio_activity_social_post_path(@post.activity)
    within("#instagram") { click_on "Desa o comparteix la imatge" }
    assert_title "instagram.jpg image/jpeg true"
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

  def within_draft(&) = within("##{dom_id @draft}", &)
  def copied = evaluate_async_script("navigator.clipboard.readText().then(arguments[0])")
end
