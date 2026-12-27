class NewsletterMailer < ApplicationMailer
  self.part = :newsletter

  # Anybody can type any address in the box, and must not fill the incidents of the board with those that get
  # no mail.
  rescue_from(PostmarkGateway::Undeliverable) { Rails.error.report it, handled: true }

  def confirmation(request)
    return unless request.usable? && PostmarkGateway.reaches?(request.email_address)

    @secret = request.secret
    mail to: request.email_address
  end
end
