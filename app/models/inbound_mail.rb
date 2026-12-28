# A mail as Postmark hands it over, after the group of info@ sent it on. Nothing in it is proof of who wrote it
# but the signature that Postmark checked.
class InboundMail
  OURS = ApplicationMailer.default[:from]
  # The mail carries a valid signature of the domain in its From. The group keeps it while it changes nothing.
  SIGNED_BY_AUTHOR = "DKIM_VALID_AU"
  WRITTEN_BY_POSTMARK = %w[X-Spam-Checker-Version X-Spam-Score X-Spam-Status X-Spam-Tests]
  ADDRESS = /[^\s<>,;"]+@[^\s<>,;"]+/
  LONGEST_TEXT = 100_000
  LONGEST_SUBJECT = 200
  # A thread can name every mail before it.
  MOST_REFERENCES = 50

  def initialize(data)
    @data = data
  end

  def id = ids_in("Message-ID").first || @data.fetch("MessageID")

  # The last ones are the nearest.
  def references = [*ids_in("References"), *ids_in("In-Reply-To")].uniq.last(MOST_REFERENCES)

  def reply? = references.any?

  # The group writes itself as the sender of a mail whose domain forbids others to send it on.
  def sender
    return from unless from == OURS

    address_in(header("X-Original-Sender")) || address_in(header("X-Original-From")) || reply_to ||
      raise(ApplicationGateway::Refused.because(:sender_unknown))
  end

  def ours? = sender == OURS

  # Where the person asks for the answer.
  def answer_to
    (reply_to unless reply_to && Member.address?(reply_to)) || sender
  end

  # As a list writes it: "Marta Prova via Info".
  def name = @data.dig("FromFull", "Name").to_s.sub(/\s+via\s+[^@]+\z/, "").delete(%("')).then { Contact::TIDY.call(it) }&.truncate(100)

  # The member who wrote it, when that is sure.
  def member
    Member.current.joins(:identity).find_by(identities: {email_address: from}) if signed_by_author? && one_author?
  end

  def to?(address) = @data.values_at("ToFull", "CcFull").flatten.compact.any? { tidy(it["Email"]) == address }

  def subject = @data["Subject"].to_s.squish.sub(/\A((re|fwd?|rv|tr|返信|転送)\s*[:：]\s*)+/i, "").truncate(LONGEST_SUBJECT).presence

  def text = (@data["TextBody"].presence || text_of_html).to_s.truncate(LONGEST_TEXT)

  # Writes them to the disk in the transaction of the message. Attached in the usual way they are written after it,
  # when the event has let go of the mail, and a disk that is full would lose them.
  # They stay as they came: analysing one would open it.
  def keep_files
    @data["Attachments"].to_a.map do |file|
      key = ActiveStorage::Blob.generate_unique_secure_token
      ActiveStorage::Blob.current_transaction.after_rollback { ActiveStorage::Blob.service.delete key }
      ActiveStorage::Blob.create_and_upload! key:, io: StringIO.new(Base64.decode64(file["Content"].to_s)), filename: file["Name"].presence || "adjunt",
        content_type: file["ContentType"].presence || "application/octet-stream", identify: false, metadata: {analyzed: true}
    end
  end

  # An answer that a program gave by itself, such as one of somebody on holidays.
  def automatic_reply? = header("Auto-Submitted").to_s.match?(/\Aauto-replied/i) || header("X-Autoreply").present?

  def sent_at
    Time.rfc2822(@data["Date"].to_s)
  rescue ArgumentError
    Time.current
  end

  def language = ("ja" if text.match?(/[\p{Hiragana}\p{Katakana}]/))

  private

  # The group can write itself there too.
  def reply_to = address_in(@data["ReplyTo"]).then { it unless it == OURS }

  def from = tidy(@data.dig("FromFull", "Email"))

  # Two of one mean that the sender wrote one, and a missing one that these may not be of Postmark.
  def signed_by_author?
    WRITTEN_BY_POSTMARK.all? { headers(it).one? } && header("X-Spam-Tests").split(/[\s,]+/).include?(SIGNED_BY_AUTHOR)
  end

  # A mail can name several, and the signature is of one of them. Without exactly one of these signs nothing says that
  # Postmark and this class read the same address, also in the name of the person.
  def one_author? = @data["From"].to_s.count("@") == 1

  def headers(name) = @data["Headers"].to_a.select { it["Name"].to_s.casecmp?(name) }.map { it["Value"].to_s }
  def header(name) = headers(name).first
  def ids_in(name) = header(name).to_s.scan(/<([^<>\s]+)>/).flatten

  # The first one that is written. Whoever sends it chooses the name too, which can look like an address.
  def address_in(text)
    first = text.to_s.gsub(/"(?:\\.|[^"\\])*"/, "").split(",").find { it.include? "@" }.to_s
    (first[/<#{ADDRESS}>/o] || first)[ADDRESS]&.then { tidy it }
  end

  def tidy(address) = Identity.normalize_value_for(:email_address, address.to_s)

  def text_of_html
    html = Nokogiri::HTML5.fragment(@data["HtmlBody"].to_s)
    html.css("noscript, template, title").remove
    ActionText::PlainTextConversion.node_to_plain_text(html).gsub(/\n{3,}/, "\n\n").strip
  rescue ArgumentError
    # Tags inside each other deeper than Nokogiri reads. It is still a message.
    @data["HtmlBody"].gsub(/<[^<>]*>/, " ").squish
  end
end
