# What Postmark reports about the mails that it sent. Each part hears every report, takes what is about its
# own mails and leaves the rest.
module PostmarkWebhook
  def self.listeners = [Contact::FamilyMessages, Message::PostmarkReports, Subscription::PostmarkReports]

  def self.process(event) = listeners.each { it.hear event.data }
end
