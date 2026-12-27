# The second copy of every file, private ones too, in Cloudflare R2. Nobody visits it: the bucket must
# never get a public address.
class R2Gateway < ApplicationGateway
  self.keys = %i[r2_access_key_id r2_account_id r2_bucket r2_secret_access_key]

  # Not the others: what stands in front of R2 may change them on the way.
  SIGNED = %w[content-md5 content-type x-amz-content-sha256]

  NotThere = Class.new(ApplicationGateway::Refused)

  # checksum is an MD5 in Base64, and R2 refuses a file that does not match it.
  def store(key, file, checksum:)
    request = Net::HTTP::Put.new(address(key), {"Content-Length" => file.size.to_s, "Content-MD5" => checksum, "Content-Type" => "application/octet-stream"})
    request.body_stream = file
    exchange signed(request)
  end

  def fetch(key, file)
    exchange(signed(Net::HTTP::Get.new(address(key)))) do |answer|
      # Otherwise a file that was cut on the way looks complete.
      answer.ignore_eof = false
      answer.read_body { file.write it }
    end
  end

  # R2 also says yes when there is no such file.
  def delete(key) = exchange(signed(Net::HTTP::Delete.new(address(key))))

  private

  def address(key) = URI("https://#{ServiceKeys[:r2_account_id]}.r2.cloudflarestorage.com/#{ServiceKeys[:r2_bucket]}/#{key}")

  def signed(request)
    request["X-Amz-Content-Sha256"] = "UNSIGNED-PAYLOAD"
    signature = signer.sign_request(http_method: request.method, url: request.uri.to_s, headers: request.each_header.to_h.slice(*SIGNED))
    signature.headers.each { |name, value| request[name] = value }
    request
  end

  def signer
    Aws::Sigv4::Signer.new(service: "s3", region: "auto", uri_escape_path: false,
      access_key_id: ServiceKeys[:r2_access_key_id], secret_access_key: ServiceKeys[:r2_secret_access_key])
  end

  # Not every 404: a wrong name of the bucket gives one too.
  def failure_in(response, host) = (explain(response) == "NoSuchKey") ? NotThere.new("#{host}: NoSuchKey") : super

  def explain(response) = response.body.to_s[%r{<Code>(\w+)</Code>}, 1]
end
