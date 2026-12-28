require "test_helper"
require "support/donating"
require "support/sample_bookings"
require "support/signing_up"
require "support/subscribing"

# Whoever writes in a form before the site opens is there to try it, so all that they leave has the test mark.
class TryingTheSiteTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Donating
  include SampleBookings
  include SigningUp
  include Subscribing

  WRITER = {given_name: "Núria", family_name: "Inventada", email_address: "nuria@example.com"}

  setup do
    LegalText.write_missing
    @allowed = Rails.configuration.x.mail_allow_list
    Rails.configuration.x.mail_allow_list = ["@example.com"]
    # What is tried is not always invented: here the activities, the families and the people are real.
    TestData.tables.each { ApplicationRecord.connection.execute "UPDATE #{it} SET test_data = 0" }
  end

  teardown { Rails.configuration.x.mail_allow_list = @allowed }

  test "while the site is not open, everything that its forms leave has the mark" do
    Part[:mail_to_everybody].switch_off

    marks = marks_of_new_rows { use_every_form }

    assert_operator marks.size, :>=, 12
    assert_empty marks.select { |_, some| some.include? false }
  end

  test "somebody who was here before stays, and what they send has the mark" do
    Part[:public_site].switch_off
    marks = marks_of_new_rows { send_donation other_amount: "3000", email_address: "merce@example.com" }

    assert_equal({"donations" => [true]}, marks)
    assert_equal [contacts(:merce), false], [Donation.sole.contact, contacts(:merce).reload.test_data]
  end

  test "a member who tries a form keeps a contact for good" do
    Part[:mail_to_everybody].switch_off
    member = Member.create! name: "Dolors Prova", email_address: "dolors@example.com"
    Contact.where(identity: member.identity).destroy_all
    send_donation other_amount: "3000", email_address: "Dolors@example.com"

    assert_equal [false, false, true], [Contact.find_by!(identity: member.identity).test_data, member.identity.reload.test_data, Donation.sole.test_data]
  end

  test "once the site is open nothing gets the mark" do
    assert_empty marks_of_new_rows { use_every_form }.select { |_, some| some.include? true }
  end

  test "whoever tried the site and becomes a member stays, with their contact" do
    Part[:mail_to_everybody].switch_off
    contact = Contact.of_visitor("dolors@example.com", name: "Dolors Prova")
    assert_equal [true, true], [contact, contact.identity].map(&:test_data)

    Member.create! name: "Dolors Prova", email_address: "Dolors@example.com"
    assert_equal [false, false], [contact, contact.identity].map { it.reload.test_data }
  end

  private

  # Every form of a visitor. Each one has to leave something, or this test would see nothing of it.
  def use_every_form
    leaves(Donation) { send_donation other_amount: "3000", email_address: "nora@example.com" }
    leaves(ContactMessage) { post_guarded contact_message_path, {contact_message: {**WRITER, body: "Bon dia!"}, consent: box(:data_abroad)} }
    leaves(ContactMessage) { post_guarded "/classes-de-catala/peticio", {class_request: {**WRITER, email_address: "alumna@example.com", phone: "090-0000-0000", level: "a2", kind: "private", times: "Dimarts"}, consent: box(:data_abroad)} }
    perform_enqueued_jobs only: CarryOutJob
    leaves(Announcement, Conversation) do
      post_guarded "/comunitat/peticio", {announcement_request: {**WRITER, email_address: "entitat@example.com", organization: "Llibreters Inventats", title: "Fira del llibre", body: "Fem una fira.", link: "", ends_on: 1.month.from_now.to_date.iso8601}, consent: box(:data_abroad)}
    end
    leaves(PhotoRefusal) { post_guarded photo_refusal_path, {photo_refusal: {name: "Núria Inventada", email_address: "nuria@example.com"}} }
    leaves(SubscriptionRequest) { perform_enqueued_jobs { subscribe "lectora@example.com" } }
    leaves(Subscription, Contact) { confirm_subscription }
    leaves(Booking, Contact) { send_answers email_address: "ve@example.com" }
    leaves(Child, Family) { save_a_child }
  end

  def save_a_child
    sign_in identities(:carla)
    get new_child_path
    post children_path, params: {consent: css_select("input[name=consent]").first&.[]("value"), child: {name: "Nil Inventat", birth_date: "2019-05-01", photos_allowed: "true"}}
  end

  def confirm_subscription
    get last_link
    form = css_select("main form").sole
    post form["action"], params: form.css("input[type=hidden]").to_h { [it["name"], it["value"]] }
  end

  def box(purpose) = Consent.read_in(Consent.missing(purpose))

  def leaves(*models)
    before = models.map(&:count)
    yield
    assert_equal before.map(&:succ), models.map(&:count), "#{models.map(&:name)} #{response.status} #{response.location}: #{response.parsed_body.css("[role=alert]").text.squish}"
  end

  # By table, the marks of what the block wrote.
  def marks_of_new_rows
    before = rows
    yield
    rows.to_h { |table, marks| [table, marks.except(*before[table].keys).values] }.reject { |_, marks| marks.empty? }
  end

  def rows = TestData.tables.to_h { |table| [table, ApplicationRecord.connection.select_rows("SELECT id, test_data FROM #{table}").to_h { |id, mark| [id, mark == 1] }] }
end
