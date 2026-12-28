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

# While one page takes the place of another, Chrome says "Node with given id does not belong to the
# document" as an unknown error, and not as an element that is gone, which Capybara looks for again
# until its time is over.
module ChromeGoneElements
  def invalid_element_errors = super | [Selenium::WebDriver::Error::UnknownError]
end
Capybara::Selenium::Driver.prepend ChromeGoneElements

# Finds a button that shows only a drawing by its name.
Capybara.enable_aria_label = true

class ApplicationSystemTestCase < ActionDispatch::SystemTestCase
  @@warm = false

  # Most of the time they wait for the page, so a processor has room for more than one.
  parallelize workers: Etc.nprocessors + 1

  driven_by :selenium, using: :headless_chrome, screen_size: [1280, 900]

  setup :start_warm

  private

  # The first pages of a process take several times longer, because it compiles their templates and starts its browser. A
  # slow computer would then need more than a test waits. The page with a text of the workspace is the heaviest one.
  def start_warm
    return if @@warm

    session = sign_in(members(:anna))
    2.times { visit gestio_activity_text_path(activities(:chestnuts), "ca") }
    visit root_path
    Capybara.reset_sessions!
    session.destroy!
    @@warm = true
  end

  def within_language(name, &) = within("section[aria-label='#{name}']", &)

  def assert_no_sideways_scroll = assert(evaluate_script("document.documentElement.scrollWidth <= document.documentElement.clientWidth"))

  # The field of a browser takes its parts in the order of its own language.
  def moment(field, time) = execute_script("document.querySelector('[id$=#{field}]').value = arguments[0]", time.strftime("%Y-%m-%dT%H:%M"))

  # In the menu of the workspace.
  def open_from_menu(group, entry)
    within "header" do
      click_on group
      click_on entry
    end
  end
end
