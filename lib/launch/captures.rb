# Pictures of the same pages of a site, for a person who compares the old one with this one.
class Launch::Captures
  WIDTHS = [390, 1280]
  # The old addresses, which both sites answer.
  PAGES = {"home" => "/", "programme" => "/patufetsprogramacio", "donations" => "/donatius"}
  # Chrome draws no longer picture.
  LONGEST = 16_000

  InTheRepository = Class.new(StandardError)

  # post is the address of one with photos, which can be another in each site.
  def initialize(host, folder:, post:)
    @site = host.include?("://") ? host : "https://#{host}"
    @folder = Pathname(folder).expand_path
    @pages = {**PAGES, "post" => post}
    raise InTheRepository, "Choose a folder outside the repository: some pictures show children." if @folder.ascend.find(&:exist?).realpath.ascend.include?(Rails.root.realpath)
  end

  def take
    # The server has no browser, and not this gem either.
    require "selenium-webdriver"
    @folder.mkpath
    browser = Selenium::WebDriver.for(:chrome, options: Selenium::WebDriver::Options.chrome(args: %w[headless=new hide-scrollbars]))
    WIDTHS.flat_map do |width|
      browser.execute_cdp "Emulation.setDeviceMetricsOverride", width:, height: 900, deviceScaleFactor: 1, mobile: width < 600
      @pages.map { |name, path| @folder.join("#{name}-#{width}.png").tap { |file| capture browser, path, width, file } }
    end
  ensure
    browser&.quit
  end

  private

  def capture(browser, path, width, file)
    browser.navigate.to "#{@site}#{path}"
    height = [scroll_through(browser), LONGEST].min
    picture = browser.execute_cdp("Page.captureScreenshot", captureBeyondViewport: true, clip: {x: 0, y: 0, width:, height:, scale: 1})
    file.binwrite Base64.decode64(picture.fetch("data"))
  end

  # The pictures further down load when somebody gets there.
  def scroll_through(browser)
    browser.manage.timeouts.script = 60
    browser.execute_async_script <<~JS
      const done = arguments[0]
      const wait = time => new Promise(resolve => setTimeout(resolve, time))
      ;(async () => {
        for (let y = 0; y < Math.min(document.documentElement.scrollHeight, #{LONGEST}); y += 600) { scrollTo(0, y); await wait(150) }
        scrollTo(0, 0)
        await wait(1000)
        done(document.documentElement.scrollHeight)
      })()
    JS
  end
end
