require "test_helper"

# Between tests Capybara 3.40.0 clears the storage of the origin "*", which Chrome refuses from
# version 158 on (teamcapybara/capybara#2865). This clears the cookies, and the storage of each
# origin the tab visited. The check makes an upgrade of Capybara ask whether it is still needed.
module ChromeStorageReset
  raise "Is ChromeStorageReset still needed with this Capybara?" unless Capybara::VERSION == "3.40.0"

  private

  def execute_cdp(command, params = {})
    return super unless params[:origin] == "*"

    super("Network.clearBrowserCookies")
    visited_origins.each { super(command, origin: it, storageTypes: "local_storage") }
  end

  def visited_origins
    entries = browser.execute_cdp("Page.getNavigationHistory").fetch("entries")
    entries.map { URI(it["url"]) }.grep(URI::HTTP).map(&:origin).uniq
  end
end
Capybara::Selenium::Driver::ChromeDriver.prepend ChromeStorageReset

# Finds a button that shows only a drawing by its name.
Capybara.enable_aria_label = true

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  driven_by :selenium, using: :headless_chrome, screen_size: [1280, 900]
end
