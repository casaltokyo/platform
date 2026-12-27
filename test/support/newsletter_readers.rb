module NewsletterReaders
  include ActiveJob::TestHelper

  NOT_YET = PostmarkGateway.method(:reaches_everybody?).unbind

  private

  def read(contact, *subjects) = subjects.each { contact.subscriptions.create! subject: it, source: "site" }

  def reader(name, *subjects, language: "ca", at: "example.com")
    Contact.create!(name: "#{name.capitalize} Prova", email_address: "#{name}@#{at}", language:).tap { read it, *subjects }
  end

  # As on the server once the platform is open.
  def for_everybody
    PostmarkGateway.define_singleton_method(:reaches_everybody?) { true }
    yield
  ensure
    PostmarkGateway.define_singleton_method(:reaches_everybody?, NOT_YET)
  end

  def send_out(issue = @issue) = issue.send_out(by: members(:anna), seen: issue.sending_mark)

  # The jobs of the batches, without those that tell Postmark who left.
  def carry_out = @issue.batches.reload.each(&:carry_out)

  # Whose links a mail has.
  def reader_of(mail) = Identity.from_newsletter(mail["List-Unsubscribe"].value[/secret=([^&>]+)/, 1].then { CGI.unescape it })

  def mails = Fake::PostmarkGateway.sent.filter_map { it[:mail] }
  def written_to = mails.flat_map(&:destinations).sort
end
