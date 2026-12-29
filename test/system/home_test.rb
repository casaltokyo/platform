require "application_system_test_case"
require "support/sample_photos"

class HomeTest < ApplicationSystemTestCase
  include SamplePhotos

  test "the home page opens with its styles and its JavaScript" do
    visit root_path

    assert_selector "h1", text: /la comunitat catalana\s+a tòquio/i
    assert_equal "700", find("h1").style("font-weight")["font-weight"]
    assert evaluate_async_script("import('@hotwired/turbo-rails').then(({ Turbo }) => arguments[0](Turbo.session.started))")
  end

  test "a phone takes the picture that is made for phones, also a wide one" do
    photo = ready_photo draw(2400, 1600)
    posts(:calcotada).update! poster: photo

    [[390, 3], [412, 2.625], [440, 3]].each do |width, points|
      page.driver.browser.execute_cdp("Emulation.setDeviceMetricsOverride", width:, height: 900, deviceScaleFactor: points, mobile: true)
      visit posts_path
      picture = "main img[srcset*='#{photo.address(:full)}']"
      find(picture).scroll_to(:center)
      assert_selector(picture) { it.evaluate_script("this.currentSrc").end_with? photo.address(:medium) }
    end
  ensure
    page.driver.browser.execute_cdp("Emulation.clearDeviceMetricsOverride")
  end
end
