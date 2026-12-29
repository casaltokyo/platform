# The one door to an outside service. Call it from a job or a Claimable row, which turn its two
# errors into another try or an incident, or from a task that has to fail. Only SpamGuarded calls one while a
# visitor waits.
class ApplicationGateway
  # What goes wrong at an outside service. The board reads its message.
  class Failure < StandardError
    def self.because(reason, **) = new(I18n.t(reason, scope: "gestio.refusals", locale: :ca, **))
  end

  # Trying again would end the same way.
  Refused = Class.new(Failure)

  # The service may answer later.
  Unavailable = Class.new(Failure)

  NETWORK_ERRORS = [EOFError, Net::HTTPBadResponse, Net::HTTPHeaderSyntaxError, Net::ProtocolError, OpenSSL::SSL::SSLError,
    SocketError, SystemCallError, Timeout::Error]

  class_attribute :keys, default: []

  # Seconds without a word from the service, or nil for a gateway that limits the whole call itself.
  class_attribute :longest_silence, default: 60

  # part: is the part on whose behalf the service is used, or nil for what belongs to none, such as
  # signing in.
  def self.current(part:)
    raise Refused.because(:part_off, part: Part[part].label) unless part.nil? || Part.on?(part)
    return "Fake::#{name}".constantize.new unless Rails.configuration.x.live_services

    missing = ServiceKeys.missing keys
    raise Refused.because(:key_missing, keys: missing.join(", ")) if missing.any?
    new
  end

  # Whether asking makes sense, for what the platform does by itself. Without it, each try would only
  # leave an incident.
  def self.ready?(part:) = (part.nil? || Part.on?(part)) && ServiceKeys.missing(keys).empty?

  private

  # With a block, the block gets a good answer before its body is read, for one that is too large for the
  # memory.
  def exchange(request, &)
    uri = request.uri
    patience = [10, longest_silence].compact.min
    # Without retries of its own: they would send a file again from where the first try stopped.
    # And an answer that is cut on the way is a failure, or half a file would look complete.
    response = Net::HTTP.start(uri.host, uri.port, use_ssl: uri.scheme == "https", open_timeout: patience, read_timeout: longest_silence, write_timeout: patience, max_retries: 0, ignore_eof: false) do |http|
      http.request(request) { |answer| yield answer if block_given? && answer.is_a?(Net::HTTPSuccess) }
    end
    return response if response.is_a? Net::HTTPSuccess

    raise failure_in(response, uri.host)
  rescue *NETWORK_ERRORS => error
    raise failure_to_reach(uri.host, error)
  end

  def failure_in(response, host)
    (temporary?(response) ? Unavailable : Refused).new("#{host}: #{response.code} #{explain response}".strip)
  end

  def failure_to_reach(host, error) = Unavailable.new("#{host}: #{error.class}")

  def temporary?(response) = response.code.to_i.then { it >= 500 || it.in?([408, 429]) }

  # A service can repeat the request, with somebody's data, in its answer. A gateway adds the
  # service's own explanation only where that cannot happen.
  def explain(response) = nil
end
