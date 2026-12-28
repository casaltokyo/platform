class PostmarkGateway < ApplicationGateway
  self.keys = %i[postmark_api_token]

  # The fault is in the address, not in our account.
  Undeliverable = Class.new(Refused)

  # The request may have arrived, so sending it again could reach people twice.
  AnswerLost = Class.new(Unavailable)

  NEVER_ARRIVED = [Errno::ECONNREFUSED, Errno::EHOSTUNREACH, Errno::ENETUNREACH, SocketError]

  # What Postmark says about one message of a batch.
  Answer = Data.define(:message_id, :code) do
    def accepted? = code.zero?
    # 300 is an address that does not exist in that form, and 406 one that Postmark no longer writes to.
    def undeliverable? = code.in?([300, 406])
  end

  # Postmark takes at most 500 in one request.
  LARGEST_BATCH = 100

  # Where a mail leaves that names no other one.
  ORDINARY_STREAM = "outbound"

  def self.stream_of(subject) = "newsletter-#{subject}"

  # Two switches: the board looks at the public site on the server, with invented people, for weeks
  # before it opens.
  def self.reaches_everybody? = Rails.configuration.x.live_services && Part.open_to_everybody?

  def self.reaches?(address)
    return true if reaches_everybody?

    list = Rails.configuration.x.mail_allow_list
    address = address.downcase
    # An address that cannot be read arrives as it was written, and the gem would send it like that.
    address.match?(/\A[^\s@,]+@[^\s@,]+\z/) && (list.include?(address) || list.include?("@#{address.split("@").last}") || Member.address?(address))
  end

  # Returns Postmark's number for the message.
  def deliver(mail)
    prepare mail
    post mail
  end

  # Gives an Answer for each mail, in the same order. Postmark takes the others when it refuses one.
  def deliver_all(mails)
    raise ArgumentError, "At most #{LARGEST_BATCH} mails at once" if mails.size > LARGEST_BATCH

    mails.each { prepare it }
    post_all mails
  end

  # Postmark's numbers for the mails of a batch that it has, by the number of the delivery.
  def find_batch(id, stream:)
    ask { it.get_messages(count: 500, offset: 0, messagestream: stream, metadata_batch: id) }
      .to_h { [it.dig(:metadata, "delivery"), it[:message_id]] }
  end

  # Whether one of the last mails arrived at an address of another domain. Before its approval, Postmark accepts
  # none for them.
  def delivered_outside?(domain)
    recent = ask { it.get_messages(count: 50, offset: 0, status: "sent") }
    recent.reject { |mail| mail[:recipients].all? { it.downcase.end_with? "@#{domain}" } }.first(20).any? do |mail|
      ask { it.get_message(mail[:message_id]) }[:message_events].any? { it["Type"] == "Delivered" && !it["Recipient"].downcase.end_with?("@#{domain}") }
    end
  end

  # So that Postmark itself sends nothing more of this stream to an address, and begins again.
  def suppress(address, stream:) = settle_suppression(address) { it.create_suppressions stream, [address] }
  def allow(address, stream:) = settle_suppression(address) { it.delete_suppressions stream, [address] }

  # A stream for a list, whose readers leave on our own page, and where Postmark tells what happens there.
  # Says what it did. The webhook is written each time, because its password can be another one by now.
  def prepare_stream(id, name:, hook:)
    ask do |client|
      stream = client.get_message_streams(count: 100).find { it[:id] == id }
      webhook = client.get_webhooks(message_stream: id).find { it[:url] == hook } if stream
      settings = {
        http_auth: {Username: "postmark", Password: ServiceKeys[:postmark_webhook_password]},
        triggers: %w[Bounce SpamComplaint SubscriptionChange].index_with { {Enabled: true} }
      }
      unless stream
        client.create_message_stream ID: id, name:, message_stream_type: "Broadcasts", subscription_management_configuration: {unsubscribe_handling_type: "Custom"}
      end
      webhook ? client.update_webhook(webhook[:id], settings) : client.create_webhook(url: hook, message_stream: id, **settings)
      [("stream made" unless stream), webhook ? "webhook updated" : "webhook made"].compact
    end
  end

  private

  def prepare(mail)
    strangers = mail.destinations.reject { self.class.reaches? it }
    raise Refused.because(:not_on_allow_list, addresses: strangers.map { "…#{it[/@[\w.-]+\z/]}" }.join(", ")) if strangers.any?

    mail.track_opens = false
    mail.track_links = :none
  end

  def post(mail) = ask { it.deliver_message(mail)[:message_id] }
  def post_all(mails) = ask { it.deliver_messages(mails) }.map { Answer.new(message_id: it[:message_id], code: it[:error_code]) }

  def settle_suppression(address, &)
    result = ask(&).fetch(:suppressions).sole
    raise Refused.because(:suppression) if result["Status"] == "Failed"
  end

  def ask
    yield Postmark::ApiClient.new(ServiceKeys[:postmark_api_token], http_open_timeout: 10, http_read_timeout: 60)
  rescue Postmark::InactiveRecipientError, Postmark::InvalidEmailRequestError => error
    raise Undeliverable, "Postmark: #{name_of error}"
  rescue Postmark::Error => error
    raise failure_class_for(error), "Postmark: #{name_of error}"
  rescue *NETWORK_ERRORS => error
    raise ((NEVER_ARRIVED.any? { error.is_a? it }) ? Unavailable : AnswerLost), "Postmark: #{error.class}"
  end

  def failure_class_for(error)
    return Unavailable if never_arrived?(error)

    error.retry? ? AnswerLost : Refused
  end

  # The gem makes one error of every timeout. 100 is the maintenance of Postmark.
  def never_arrived?(error)
    error.cause.is_a?(Net::OpenTimeout) || error.try(:status_code) == 429 || (error.try(:status_code) == 503 && error.parsed_body["ErrorCode"] == 100)
  end

  # Postmark's own message quotes the addresses, and this one reaches the log.
  def name_of(error)
    [error.class.name.demodulize, error.try(:error_code) || error.try(:status_code)].compact.join(" ")
  end
end
