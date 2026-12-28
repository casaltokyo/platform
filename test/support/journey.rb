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
      everything_is_older_than Time.zone.local(2027, 1, 10, 12)
      travel_to Time.zone.local(2027, 1, 10, 12)
    end
    teardown do
      Capybara.default_max_wait_time = 2
      on_a_computer
    end
  end

  private

  # The fixtures are written with the real clock, which leaves the day of the journey behind.
  def everything_is_older_than(day)
    ApplicationRecord.connection.then do |database|
      database.tables.select { database.column_exists? it, :created_at }.each do |table|
        database.update "UPDATE #{table} SET created_at = #{database.quote day - 1.day} WHERE created_at >= #{database.quote day}"
      end
    end
  end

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

  # From the last step of a sign-up to its confirmation, which only what Stripe says brings.
  def pay_by_card
    choose I18n.t("bookings.details.ways.online", ways: nil, locale: :ca).delete_suffix("）").strip, exact: false
    find("form[action$='/confirmacio'] input[type=submit]").click
    assert_selector "h1", text: I18n.t("open.payments.new.title", locale: :ca)
    find("#card-number input").set "4242 4242 4242 4242"
    find("button[value=card]:enabled").click
    assert_selector "h1", text: I18n.t("open.payments.show.title", locale: :ca)
    stripe_says "payment_intent.succeeded", Payment.sole
    assert_selector "h1", text: I18n.t("open.bookings.show.titles.confirmed", locale: :ca), wait: 10
  end
end
