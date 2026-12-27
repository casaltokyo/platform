# What Postmark tells about a mail that it sent. Whoever complains gets nothing more of any subject, and so does
# whoever has a main address that does not exist: a second one gets no newsletter.
module PostmarkWebhook
  REASONS = {"SpamComplaint" => "complaint", "HardBounce" => "dead_address"}

  def self.process(event)
    return change_subscription(event.data) if event.data["RecordType"] == "SubscriptionChange"

    # Type and not RecordType, because a mail that only comes late is a Bounce too.
    reason = REASONS[event.data["Type"]] or return

    address = event.data.fetch("Email")
    SubscriptionRequest.where(email_address: address).delete_all
    identity = Identity.find_by(email_address: address)
    contact = identity&.contact
    contact&.leave_newsletter because: reason if reason == "complaint" || contact&.identity == identity
  end

  # Somebody left with a button of Postmark, or was taken out in its own pages. What we told it comes back here
  # as "Customer". A complaint and an address that does not exist have a message of their own.
  def self.change_subscription(data)
    return unless data["SuppressSending"] && data["SuppressionReason"] == "ManualSuppression" && data["Origin"] != "Customer"

    subject = Subscription::SUBJECTS.find { PostmarkGateway.stream_of(it) == data["MessageStream"] } or return
    Identity.find_by(email_address: data.fetch("Recipient"))&.contact&.leave_newsletter because: :asked, subjects: [subject]
  end
  private_class_method :change_subscription
end
