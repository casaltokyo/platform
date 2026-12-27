# The one door to an outside service. Call it from a job or a Claimable row, which turn its two
# errors into another try or an incident, or from a task of the deploy, which has to fail.
class ApplicationGateway
  # Trying again would end the same way.
  class Refused < StandardError
    def self.because(reason, **) = new(I18n.t(reason, scope: "gestio.refusals", locale: :ca, **))
  end

  # The service may answer later.
  Unavailable = Class.new(StandardError)

  NETWORK_ERRORS = [EOFError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Net::ProtocolError, OpenSSL::SSL::SSLError,
    SocketError, SystemCallError, Timeout::Error]

  class_attribute :keys, default: []

  # part: is the part on whose behalf the service is used, or nil for what belongs to none, such as
  # signing in.
  def self.current(part:)
    raise Refused.because(:part_off, part: Part[part].label) unless part.nil? || Part.on?(part)
    return "Fake::#{name}".constantize.new unless Rails.configuration.x.live_services

    missing = ServiceKeys.missing keys
    raise Refused.because(:key_missing, keys: missing.join(", ")) if missing.any?
    new
  end

  private

  def exchange(request)
    uri = request.uri
    # Without retries of its own: they would send a file again from where the first try stopped.
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: 10, read_timeout: 60, write_timeout: 10, max_retries: 0) { it.request request }
    return response if response.is_a? Net::HTTPSuccess

    raise (temporary?(response) ? Unavailable : Refused).new("#{uri.host}: #{response.code} #{explain response}".strip)
  rescue *NETWORK_ERRORS => error
    raise Unavailable, "#{uri.host}: #{error.class}"
  end

  def temporary?(response) = response.code.to_i.then { it >= 500 || it.in?([408, 429]) }

  # A service can repeat the request, with somebody's data, in its answer. A gateway adds the
  # service's own explanation only where that cannot happen.
  def explain(response) = nil
end
