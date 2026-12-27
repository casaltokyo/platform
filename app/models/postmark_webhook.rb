# What Postmark tells about a mail that it sent. Whoever complains, or whose address does not exist, gets
# nothing more of any subject.
module PostmarkWebhook
  REASONS = {"SpamComplaint" => "complaint", "HardBounce" => "dead_address"}

  # Type and not RecordType, because a mail that only comes late is a Bounce too.
  def self.process(event)
    reason = REASONS[event.data["Type"]] or return

    address = Identity.normalize_value_for(:email_address, event.data.fetch("Email"))
    SubscriptionRequest.where(email_address: address).delete_all
    Identity.find_by(email_address: address)&.contact&.leave_newsletter because: reason
  end
end
