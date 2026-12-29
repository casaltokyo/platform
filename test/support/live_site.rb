require "rack/mock"

# The application behind an invented address and an invented Cloudflare. A test can put another answer in the place of
# a page: `answers["/"] = [404, {}, ""]`.
module LiveSite
  HOST = "casal.example.com"

  # Only these old addresses, because there are hundreds.
  OLD = {"/rekishi" => "/rekishi", "/arxiupatufets" => "/patufets/arxiu", "/so/*" => "/blog"}

  # What the domain says about its mail when all is well.
  class Domain
    Records = Resolv::DNS::Resource::IN
    GOOD = {
      ["casal.example", Records::NS] => [Records::NS.new(Resolv::DNS::Name.create("ns.example.com."))],
      ["casal.example", Records::MX] => [Records::MX.new(1, Resolv::DNS::Name.create("aspmx.l.google.com."))],
      ["casal.example", Records::TXT] => [Records::TXT.new("v=spf1 include:_spf.google.com ~all")],
      ["google._domainkey.casal.example", Records::TXT] => [Records::TXT.new("v=DKIM1; k=rsa; ", "p=abc")],
      ["_dmarc.casal.example", Records::TXT] => [Records::TXT.new("v=DMARC1; p=none")],
      ["pm-bounces.casal.example", Records::CNAME] => [Records::CNAME.new(Resolv::DNS::Name.create("pm.mtasv.net."))]
    }

    attr_reader :records

    def initialize = @records = GOOD.dup
    def getresources(name, type) = records.fetch([name, type], [])
  end

  private

  def answers = @_answers ||= {}
  def domain = @_domain ||= Domain.new
  def mail_records = Launch::MailRecords.new(domain: "casal.example", dns: domain)

  def on_the_live_site(old: OLD)
    before, Rails.configuration.x.site_hosts = Rails.configuration.x.site_hosts, [HOST]
    LegalText.write_missing
    ["/rekishi", "/patufets/arxiu", "/contacte"].each { page_at it }
    stub_request(:any, %r{\Ahttps://#{HOST}/}o).to_return { |request| answer(request) }
    Tempfile.create do |file|
      file.write old.map { |line| line.join("\t") + "\n" }.join
      file.close
      stub_const(LegacyAddresses, :FILE, Pathname(file.path)) do
        LegacyAddresses.new(LegacyAddresses::FILE).write
        yield
      end
    end
  ensure
    Rails.configuration.x.site_hosts = before
  end

  def page_at(path)
    return if Address.exists?(path:)

    page = Page.create!
    page.move_to path
    page.save_draft("ca", seen: nil, by: nil, title: "Prova", blocks: [{kind: "text", body: "<p>Hola</p>"}]).publish(by: nil)
  end

  def answer(request)
    path = request.uri.request_uri
    prepared = answers[path] unless request.headers.key?("Turbo-Frame")
    status, headers, body = prepared || Rails.application.call(Rack::MockRequest.env_for("https://#{HOST}#{path}", request.headers.to_h.transform_keys { "HTTP_#{it.upcase.tr "-", "_"}" }))
    content = Rack::MockResponse.new(status, headers, body.is_a?(String) ? [body] : body).body
    stored = headers["cache-control"].to_s.include? "s-maxage"
    {status:, headers: {**headers, "cf-cache-status" => stored ? "HIT" : "BYPASS"}, body: content}
  end
end
