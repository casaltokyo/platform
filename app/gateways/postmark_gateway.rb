class PostmarkGateway < ApplicationGateway
  self.keys = %i[postmark_api_token]

  # Returns Postmark's number for the message.
  def deliver(mail)
    strangers = open_to_everybody? ? [] : mail.destinations.reject { allowed? it }
    raise Refused.because(:not_on_allow_list, addresses: hide(strangers.join(", "))) if strangers.any?

    mail.track_opens = false
    mail.track_links = :none
    post mail
  end

  private

  def post(mail)
    client = Postmark::ApiClient.new(ServiceKeys[:postmark_api_token], http_open_timeout: 10, http_read_timeout: 60)
    client.deliver_message(mail)[:message_id]
  rescue Postmark::Error => error
    raise (later?(error) ? Unavailable : Refused).new("Postmark: #{hide error.message}")
  rescue *NETWORK_ERRORS => error
    raise Unavailable, "Postmark: #{error.class}"
  end

  def later?(error) = error.retry? || (error.try(:status_code) == 429)

  # The message of an error reaches the log. The first letter and the domain are enough for the board.
  def hide(text) = text.gsub(/([^\s@,:<"])[^\s@,:<"]*@/, '\1…@')

  def open_to_everybody? = Rails.configuration.x.live_services && Part.on?(:public_site)

  # An address that cannot be read arrives as it was written, and the gem would send it like that.
  def allowed?(address)
    list = Rails.configuration.x.mail_allow_list
    address = address.downcase
    address.match?(/\A[^\s@,]+@[^\s@,]+\z/) && (list.include?(address) || list.include?("@#{address.split("@").last}"))
  end
end
