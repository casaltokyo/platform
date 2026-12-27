require "net/http"

# Looks at the live site through Cloudflare, which no test can.
class EdgeCheck
  # A purge can come between two requests, so a page gets several chances to be a HIT.
  TRIES = 4

  # An answer with one of these comes from a stored copy.
  STORED = %w[EXPIRED HIT REVALIDATED STALE UPDATING]

  def initialize(host, pause: 2)
    @host = host
    @pause = pause
  end

  # What is wrong, one line for each address.
  def problems(addresses = SiteAddresses.list)
    raise "There is no public address to check" if addresses.none?(&:public?)

    addresses.filter_map do |address|
      problem = address.public? ? problem_when_stored(address.path) : problem_when_private(address.path)
      "#{@host}#{address.path}: #{problem}" if problem
    end
  end

  private

  def problem_when_stored(path)
    response = nil
    TRIES.times do
      response = get(path)
      break if response["cf-cache-status"] == "HIT"
      sleep @pause
    end

    if response.code != "200" then "answers #{response.code}"
    elsif response["set-cookie"] then "sets a cookie"
    elsif response["cache-control"].to_s.exclude?("max-age=0") then "browsers may keep it: #{response["cache-control"].inspect}"
    elsif response["cf-cache-status"] != "HIT" then "is not stored: #{response["cf-cache-status"].inspect}"
    elsif (problem = problem_when_private(path, "Turbo-Frame" => "check")) then "in a Turbo Frame, #{problem}"
    end
  end

  def problem_when_private(path, headers = {})
    responses = Array.new(2) { get path, headers }

    if responses.any? { it["cf-cache-status"].in? STORED } then "is stored"
    elsif responses.any? { it["cache-control"].to_s.exclude? "no-store" } then "does not forbid storing it"
    end
  end

  def get(path, headers = {})
    Net::HTTP.start(@host, 443, use_ssl: true, open_timeout: 10, read_timeout: 30) { it.get path, headers }
  end
end
