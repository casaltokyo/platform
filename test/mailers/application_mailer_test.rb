require "test_helper"

class ApplicationMailerTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  # Stand for a single message that belongs to no part, and for the newsletter.
  class SingleMailer < ApplicationMailer
    def hello(address) = mail(to: address, subject: "Hola", body: "Hola", content_type: "text/plain")
  end

  class IssueMailer < SingleMailer
    self.part = :newsletter
  end

  class PosterMailer < ApplicationMailer
    def poster(file) = mail(to: "anna@example.com", subject: "Hola", body: file.url, content_type: "text/plain")
  end

  test "a public file has its whole address in a mail, in both languages, and not in a page" do
    file = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("%PDF"), filename: "a.pdf", service_name: StoredFile::PUBLIC)

    %i[ca ja].each do |language|
      assert_equal "http://example.com/fitxers-publics/#{file.key}", I18n.with_locale(language) { PosterMailer.poster(file).body.to_s }
    end
    assert_equal "/fitxers-publics/#{file.key}", file.url
  end

  test "a message goes through Postmark's class" do
    SingleMailer.hello("anna@example.com").deliver_now

    assert_equal ["anna@example.com"], Fake::PostmarkGateway.sent.sole[:mail].to
  end

  test "on the server, with the newsletter off, an issue sends nothing and leaves an incident" do
    Part[:newsletter].switch_off
    sending = stub_request(:post, "https://api.postmarkapp.com/email")

    on_the_server(postmark_api_token: "token") do
      perform_enqueued_jobs { IssueMailer.hello("anna@example.com").deliver_later }
    end

    assert_not_requested sending
    incident = Incident.unsolved.sole
    assert_equal "mail_job", incident.kind
    assert_includes incident.reason, "Butlletí"
  end

  test "mail that belongs to no part does not wait for one" do
    Part.list.each(&:switch_off)
    perform_enqueued_jobs { SingleMailer.hello("anna@example.com").deliver_later }

    assert_equal 1, Fake::PostmarkGateway.sent.size
    assert_empty Incident.all
  end

  test "a message to an address that is not on the allow list leaves an incident, and not five tries" do
    perform_enqueued_jobs { SingleMailer.hello("other@example.org").deliver_later }

    assert_empty Fake::PostmarkGateway.sent
    assert_performed_jobs 1
    assert_includes Incident.unsolved.sole.reason, "…@example.org"
  end

  test "a message that Postmark cannot take now is tried five times and leaves one incident" do
    Fake::PostmarkGateway.fail_with ApplicationGateway::Unavailable.new("503")
    perform_enqueued_jobs { SingleMailer.hello("anna@example.com").deliver_later }

    assert_performed_jobs 5
    assert_equal ["503", 1], Incident.sole.then { [it.reason, it.times] }
  end

  test "the log names no address" do
    log = StringIO.new
    before, ActiveJob::Base.logger = ActiveJob::Base.logger, ActiveSupport::Logger.new(log)
    perform_enqueued_jobs { SingleMailer.hello("other@example.org").deliver_later }

    assert_includes log.string, "MailJob"
    assert_not_includes log.string, "other@"
  ensure
    ActiveJob::Base.logger = before
  end
end
