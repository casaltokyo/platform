# What Postmark tells about a mail that it sent. Whoever complains gets nothing more of any subject, and so does
# whoever has a main address that does not exist: a second one gets no newsletter.
module PostmarkWebhook
  REASONS = {"SpamComplaint" => "complaint", "HardBounce" => "dead_address"}

  # Type and not RecordType, because a mail that only comes late is a Bounce too.
  def self.process(event)
    reason = REASONS[event.data["Type"]] or return

    address = event.data.fetch("Email")
    SubscriptionRequest.where(email_address: address).delete_all
    identity = Identity.find_by(email_address: address)
    contact = identity&.contact
    contact&.leave_newsletter because: reason if reason == "complaint" || contact&.identity == identity
  end
end
