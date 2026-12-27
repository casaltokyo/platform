require "support/guarded_forms"

module Subscribing
  include GuardedForms

  private

  def subscribe(email_address, path: subscription_path, read: Consent.question(:newsletter, language: path.start_with?("/ja") ? "ja" : "ca").read, **)
    post_guarded(path, {read:, subscription_request: {email_address:}}, **)
  end

  def last_link
    mail = Fake::PostmarkGateway.sent.last[:mail]
    URI(mail.text_part.body.decoded[%r{https?://\S+}]).request_uri
  end
end
