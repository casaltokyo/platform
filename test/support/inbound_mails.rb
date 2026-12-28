# Mails as Postmark hands them over, after the group of info@ sent them on. The shape is the one of its
# documentation, and the people are invented.
module InboundMails
  include ActiveJob::TestHelper

  PASSWORD = "secret"

  private

  def mail(from: "Marta Prova <marta@example.com>", to: "info@casal.tokyo", cc: nil, subject: "Classes de català", text: "Bon dia! Quan comencen?", html: nil,
    id: "#{SecureRandom.hex(8)}@mail.example.com", refers_to: [], signed: true, reply_to: nil, headers: {}, files: [], date: Time.current, from_line: from)
    refers_to = Array(refers_to).map { "<#{it}>" }
    written = {
      "Message-ID" => "<#{id}>",
      "References" => refers_to.join(" ").presence,
      "In-Reply-To" => refers_to.last,
      "X-Spam-Checker-Version" => "SpamAssassin 3.4.0",
      "X-Spam-Score" => "-0.1",
      "X-Spam-Status" => "No",
      "X-Spam-Tests" => ["SPF_PASS", *(%w[DKIM_SIGNED DKIM_VALID DKIM_VALID_AU] if signed)].join(","),
      "X-Original-Sender" => address(from)["Email"],
      **headers
    }.compact
    {FromName: address(from)["Name"], MessageStream: "inbound", From: from_line, FromFull: address(from), To: to, ToFull: [address(to)], Cc: cc.to_s, CcFull: [cc].compact.map { address it },
     OriginalRecipient: "abc@inbound.example.com", Subject: subject, MessageID: SecureRandom.uuid, ReplyTo: reply_to.to_s, MailboxHash: "", Date: date.rfc2822, TextBody: text, HtmlBody: html.to_s,
     StrippedTextReply: "", Tag: "", Headers: written.flat_map { |name, values| Array(values).map { {Name: name, Value: it} } },
     Attachments: files.map { |name, type, content| {Name: name, Content: Base64.strict_encode64(content), ContentType: type, ContentLength: content.bytesize, ContentID: ""} }}
  end

  def address(text)
    name, email = text.match(/\A(?:(.*) )?<?([^<>\s]+)>?\z/).captures
    {"Email" => email, "Name" => name.to_s, "MailboxHash" => ""}
  end

  def arrive(data = nil, password: PASSWORD, only: nil, **)
    with_keys postmark_webhook_password: PASSWORD do
      perform_enqueued_jobs(only:) do
        post hooks_postmark_inbound_path, params: (data || mail(**)).to_json, headers: {"Content-Type" => "application/json", "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("postmark", password)}
      end
    end
  end

  def answered_by_mail(from: "Anna <#{@anna.email_address}>", to: "marta@example.com", cc: "info@casal.tokyo", refers_to: "a@mail.example.com", text: "Al setembre.", **)
    arrive(from:, to:, cc:, refers_to:, text:, **)
  end
end
