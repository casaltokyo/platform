require "application_system_test_case"
require "support/subscribing"

class SubscriptionBoxTest < ApplicationSystemTestCase
  include ActiveJob::TestHelper
  include Subscribing

  BOX = "section[aria-labelledby=newsletter-title]"

  # Stands for the script of Cloudflare: the test decides when the answer comes.
  CLOUDFLARE = <<~JAVASCRIPT
    window.asked = 0
    window.turnstile = {
      render (element, options) {
        window.asked++
        window.answer = token => {
          element.innerHTML = '<input type="hidden" name="cf-turnstile-response">'
          element.firstChild.value = token
          options.callback(token)
        }
        window.beginInteraction = () => options['before-interactive-callback']()
        window.endInteraction = () => options['after-interactive-callback']()
        window.failCheck = () => options['error-callback']('300030')
        return 'widget-1'
      },
      remove () { window.removed = true }
    }
  JAVASCRIPT

  test "somebody subscribes from the home page, confirms in the mail and chooses subjects" do
    visit root_path
    perform_enqueued_jobs do
      subscribe_in_box "nova@example.com"
      assert_selector "h1", text: "Mira el correu"
    end

    visit last_link
    click_on "Vull rebre el butlletí"
    assert_text "Rebràs el butlletí general"
    assert_checked_field "Butlletí general"
    check "Activitats"
    click_on "Desa els canvis"
    assert_text "Canvis desats."
    assert_equal %w[activities general], Identity.find_by!(email_address: "nova@example.com").contact.subjects.sort

    click_on "No vull rebre res més"
    assert_text "No rebràs cap més butlletí"
    assert_no_button "No vull rebre res més"
    assert_no_checked_field "Activitats"
  end

  test "the check of Cloudflare starts with the first touch, and whoever is quicker waits for it" do
    with_cloudflare do
      visit "/ja"
      assert_selector BOX
      assert_equal 0, evaluate_script("window.asked")

      in_box do
        fill_in "メールアドレス", with: "nova@example.com"
        click_on "登録"
      end
      assert_equal 1, evaluate_script("window.asked")
      execute_script "window.failCheck()"
      assert_selector "form [role=alert]", text: "確認できませんでした"
      assert_empty SubscriptionRequest.all

      execute_script "window.answer('token')"
      assert_selector "h1", text: "メールをご確認ください"
      assert_equal "nova@example.com", SubscriptionRequest.sole.email_address
      assert evaluate_script("window.removed")
    end
  end

  test "whoever presses after the check has failed is told so, and coming back begins again" do
    with_cloudflare do
      visit root_path
      fill_in "Correu electrònic", with: "nova@example.com"
      execute_script "window.failCheck()"
      assert_no_selector "form [role=alert]"
      in_box { click_on "Enviar" }
      assert_selector "form [role=alert]", text: "comprovar que ho enviï una persona"

      execute_script "Turbo.visit('#{new_photo_refusal_path}')"
      assert_current_path new_photo_refusal_path
      go_back
      assert_field "Correu electrònic"
      assert_no_selector "form [role=alert]"
    end
  end

  test "whoever gets no answer from Cloudflare is told where to write, and an answer that comes late still sends the form" do
    with_cloudflare do
      visit root_path
      assert_selector "form[data-controller=turnstile]"
      execute_script "document.querySelector('form[data-controller=turnstile]').dataset.turnstilePatienceValue = 300"
      subscribe_in_box "nova@example.com"
      assert_selector "form [role=alert]", text: "escriu-nos a info@casal.tokyo"
      assert_empty SubscriptionRequest.all

      execute_script "window.answer('token')"
      assert_selector "h1", text: "Mira el correu"
    end
  end

  test "whoever is solving the check of Cloudflare is not told that it failed" do
    with_cloudflare do
      visit root_path
      assert_selector "form[data-controller=turnstile]"
      execute_script "document.querySelector('form[data-controller=turnstile]').dataset.turnstilePatienceValue = 300"
      fill_in "Correu electrònic", with: "nova@example.com"
      execute_script "window.beginInteraction()"
      in_box { click_on "Enviar" }
      sleep 0.6
      assert_equal 1, evaluate_script("window.asked")
      assert_no_selector "form [role=alert]"

      execute_script "window.endInteraction()"
      assert_selector "form [role=alert]"
      execute_script "window.beginInteraction()"
      assert_no_selector "form [role=alert]"
    end
  end

  test "without the script of Cloudflare the form says that it cannot be sent" do
    on_the_server(turnstile_site_key: "site", turnstile_secret_key: "secret", postmark_api_token: "token") do
      page.driver.browser.execute_cdp("Network.enable")
      page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: ["*challenges.cloudflare.com*"])
      visit root_path
      assert_field "Correu electrònic"
      assert_no_selector "script[src*='challenges.cloudflare.com']", visible: :all

      subscribe_in_box "nova@example.com"
      assert_selector "form [role=alert]", text: "comprovar que ho enviï una persona"
      assert_empty SubscriptionRequest.all
    ensure
      page.driver.browser.execute_cdp("Network.setBlockedURLs", urls: [])
    end
  end

  test "after a refusal the form asks again" do
    with_cloudflare(success: false) do
      visit root_path
      subscribe_in_box "nova@example.com"
      execute_script "window.answer('token')"
      assert_selector "[role=alert]", text: "comprovar que ho enviï una persona"
      assert_field "Correu electrònic", with: "nova@example.com"

      cloudflare_says true
      click_on "Enviar"
      assert_equal 2, evaluate_script("window.asked")
      execute_script "window.answer('another')"
      assert_selector "h1", text: "Mira el correu"
    end
  end

  private

  # The home page has another form at its end.
  def in_box(&) = within(BOX, &)

  def subscribe_in_box(address)
    in_box do
      fill_in "Correu electrònic", with: address
      click_on "Enviar"
    end
  end

  def with_cloudflare(success: true)
    cloudflare_says success
    script = page.driver.browser.execute_cdp("Page.addScriptToEvaluateOnNewDocument", source: CLOUDFLARE)
    on_the_server(turnstile_site_key: "site", turnstile_secret_key: "secret", postmark_api_token: "token") { yield }
  ensure
    page.driver.browser.execute_cdp("Page.removeScriptToEvaluateOnNewDocument", identifier: script["identifier"])
  end

  def cloudflare_says(success) = stub_request(:post, TurnstileGateway::ADDRESS.to_s).to_return(body: {success:}.to_json)
end
