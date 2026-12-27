require "net/http"

# Looks at the live site through Cloudflare, which no test can.
class EdgeCheck
  # A purge can come between two requests, so a page gets several chances to be a HIT.
  TRIES = 4

  # An answer with one of these comes from a stored copy.
  STORED = %w[EXPIRED HIT REVALIDATED STALE UPDATING]

  # A purge waits for its turn, and another one follows 30 seconds later.
  DELETED_WITHIN = 2.minutes

  Unreachable = Class.new(StandardError)

  # Puts a file of its own in the public store, looks at it on every host, and deletes it.
  def self.problems_with_files(hosts, pause: 2)
    checks = hosts.map { new it, pause: }
    content = SecureRandom.hex
    file = ActiveStorage::Blob.create_and_upload!(io: StringIO.new(content), filename: "edge_check.bin", service_name: StoredFile::PUBLIC)
    path = file.url

    problems = checks.filter_map { it.problem_with_file path, content }
    file.destroy!
    return [*problems, "Not checked: whether a deleted file leaves Cloudflare, because it was not stored right."] if problems.any?

    deadline = DELETED_WITHIN.from_now
    checks.filter_map { it.problem_with_deleted_file path, deadline }
  ensure
    file.destroy! if file&.persisted?
  end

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

  def problem_with_file(path, content)
    response = get_until_stored(path)
    part = get(path, "Range" => "bytes=1-3")

    problem = if response.code != "200" then "answers #{response.code}"
    elsif response.body != content then "is another file"
    elsif response["set-cookie"] then "sets a cookie"
    elsif response["cache-control"].to_s.split(/,\s*/).exclude?("max-age=#{PublicFilesController.browsers_keep_for.to_i}") then "browsers may keep it for another time: #{response["cache-control"].inspect}"
    elsif response["cf-cache-status"] != "HIT" then "is not stored: #{response["cf-cache-status"].inspect}"
    elsif [part.code, part.body] != ["206", content[1..3]] then "a part of it answers #{part.code}"
    end
    "#{@host}#{path}: #{problem}" if problem
  end

  def problem_with_deleted_file(path, deadline)
    until (code = get(path).code) == "404"
      return "#{@host}#{path}: was deleted and still answers #{code}" if deadline.past?
      sleep @pause
    end
  end

  private

  def problem_when_stored(path)
    response = get_until_stored(path)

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

  def get_until_stored(path)
    response = nil
    TRIES.times do
      response = get(path)
      break if response["cf-cache-status"] == "HIT"
      sleep @pause
    end
    response
  end

  def get(path, headers = {})
    Net::HTTP.start(@host, 443, use_ssl: true, open_timeout: 10, read_timeout: 30) { it.get path, headers }
  rescue *ApplicationGateway::NETWORK_ERRORS => error
    raise Unreachable, "#{@host}: #{error.class}"
  end
end
