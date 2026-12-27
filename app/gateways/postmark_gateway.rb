class PostmarkGateway < ApplicationGateway
  self.keys = %i[postmark_api_token]

  # Returns Postmark's number for the message.
  def deliver(mail)
    strangers = open_to_everybody? ? [] : mail.destinations.reject { allowed? it }
    raise Refused.because(:not_on_allow_list, addresses: strangers.map { "…#{it[/@[\w.-]+\z/]}" }.join(", ")) if strangers.any?

    mail.track_opens = false
    mail.track_links = :none
    post mail
  end

  private

  def post(mail)
    client = Postmark::ApiClient.new(ServiceKeys[:postmark_api_token], http_open_timeout: 10, http_read_timeout: 60)
    client.deliver_message(mail)[:message_id]
  rescue Postmark::Error => error
    raise (later?(error) ? Unavailable : Refused).new("Postmark: #{name_of error}")
  rescue *NETWORK_ERRORS => error
    raise Unavailable, "Postmark: #{error.class}"
  end

  def later?(error) = error.retry? || (error.try(:status_code) == 429)

  # Postmark's own message quotes the addresses, and this one reaches the log.
  def name_of(error)
    [error.class.name.demodulize, error.try(:error_code) || error.try(:status_code)].compact.join(" ")
  end

  # Two switches: the board looks at the public site on the server, with invented people, for weeks
  # before it opens.
  def open_to_everybody? = Rails.configuration.x.live_services && Part.on?(:public_site) && Part.on?(:mail_to_everybody)

  # An address that cannot be read arrives as it was written, and the gem would send it like that.
  def allowed?(address)
    list = Rails.configuration.x.mail_allow_list
    address = address.downcase
    address.match?(/\A[^\s@,]+@[^\s@,]+\z/) && (list.include?(address) || list.include?("@#{address.split("@").last}") || Member.address?(address))
  end
end
