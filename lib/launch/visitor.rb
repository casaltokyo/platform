require "net/http"

# Asks a site for its addresses, over one connection, as the browser of a phone.
class Launch::Visitor
  BROWSER = {"User-Agent" => "Mozilla/5.0 (iPhone; CPU iPhone OS 19_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/19.0 Mobile/15E148 Safari/604.1"}

  attr_reader :host

  def initialize(host) = @host = host

  def visit
    Net::HTTP.start(host, 443, use_ssl: true, open_timeout: 10, read_timeout: 30, keep_alive_timeout: 30) do |http|
      @http = http
      yield self
    end
  rescue *ApplicationGateway::NETWORK_ERRORS => error
    raise Launch::Unreachable, "https://#{host} does not answer (#{error.class})"
  end

  def open(address) = @http.get(address.request_uri, BROWSER)

  # query is as it stands in an address, and path is not.
  def get(path, query: nil, **headers) = @http.get([URI::RFC2396_PARSER.escape(path), query].compact.join("?"), BROWSER.merge(headers.transform_keys(&:to_s)))
end
