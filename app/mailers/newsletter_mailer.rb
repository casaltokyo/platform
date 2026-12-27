class NewsletterMailer < ApplicationMailer
  self.part = :newsletter

  # As with the codes to sign in: while mail does not reach everybody, anybody could fill the incidents of the
  # board.
  def confirmation(request)
    return unless request.usable? && PostmarkGateway.reaches?(request.email_address)

    @secret = request.secret
    mail to: request.email_address
  end
end
