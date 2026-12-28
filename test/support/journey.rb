require "support/paying"
require "support/sample_photos"

# One way through the platform from its beginning to its end, with the browser of each person who has a part in it.
# What the platform does by itself runs where the test says so.
module Journey
  extend ActiveSupport::Concern
  include ActiveJob::TestHelper
  include Paying
  include SamplePhotos

  included do
    setup do
      # A change of a text is saved after two seconds.
      Capybara.default_max_wait_time = 6
      LegalText.write_missing
      travel_to Time.zone.local(2027, 1, 10, 12)
    end
    teardown do
      Capybara.default_max_wait_time = 2
      on_a_computer
    end
  end

  private

  def on_a_phone = page.current_window.resize_to(390, 844)
  def on_a_computer = page.current_window.resize_to(1280, 900)

  # Another person takes the browser.
  def as(person)
    page.driver.browser.manage.delete_all_cookies
    sign_in person if person
  end

  def as_a_visitor = as(nil)

  # What waits, what that asks for, and what is due a minute later.
  def let_the_platform_work
    travel_to 1.minute.from_now
    UnfinishedWorkJob.perform_later
    perform_enqueued_jobs while enqueued_jobs.any? { it["job_class"] != "EdgePurgeJob" }
  end

  # The last mail for an address, or the one that says something.
  def mail_to(address, about: nil) = mails.rfind { it.to == [address] && (about.nil? || it.subject.include?(about)) } || flunk("No mail for #{address} about #{about.inspect}: #{mails.map { |mail| [mail.to, mail.subject] }}")

  def link_in(mail, containing:) = URI(words_of(mail)[%r{https?://\S*#{Regexp.escape containing}\S*}] || flunk("No #{containing} in the mail")).request_uri

  def words_of(mail) = (mail.text_part || mail).body.decoded

  # The field of a browser takes its parts in the order of its own language.
  def moment(field, time) = execute_script("document.querySelector('[id$=#{field}]').value = arguments[0]", time.strftime("%Y-%m-%dT%H:%M"))
end
