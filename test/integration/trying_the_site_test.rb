require "test_helper"
require "support/donating"
require "support/sample_bookings"
require "support/sample_expenses"
require "support/signing_up"
require "support/subscribing"

# Whoever writes in a form before the site opens is there to try it, so all that they leave has the test mark.
class TryingTheSiteTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include Donating
  include SampleBookings
  include SampleExpenses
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
    @writer = "merce@example.com"
    marks = marks_of_new_rows { use_forms_of_a_writer }

    assert_operator marks.size, :>=, 6
    assert_empty marks.select { |_, some| some.include? false }
    assert_equal [contacts(:merce), false], [Donation.sole.contact, contacts(:merce).reload.test_data]
    assert_not marks.key?("contacts")
  end

  test "the family that somebody who was here before begins in a trial has the mark" do
    Part[:public_site].switch_off
    contact = Contact.for("carla@example.com", name: "Carla Inventada")
    contact.update! family: nil
    save_a_child

    assert_equal [false, true, true], [contact, contact.reload.family, Child.order(:id).last].map(&:test_data)
  end

  test "what comes with a personal link has the mark while the site is tried, and not afterwards" do
    [[:switch_off, true], [:switch_on, false]].each do |switch, mark|
      Part[:mail_to_everybody].public_send switch
      link = activities(:walk).open_photo_link(by: members(:anna))
      leaves(PhotoSender) { post_guarded photo_sender_path, {secret: link.secret, photo_sender: {name: "Pau Inventat"}, consent: Consent.read_in(Consent.missing(:photo_sending, :data_abroad))} }
      photo = PhotoUpload.receive(Rack::Test::UploadedFile.new(draw(60, 40), "image/jpeg"), from: PhotoSender.order(:id).last)
      leaves(Expense) { post outside_expenses_path, params: {secret: outside_link.secret, expense: {receipt: Rack::Test::UploadedFile.new(draw(60, 40), "image/jpeg"), total: "1100"}} }

      assert_equal [mark] * 4, [PhotoSender.order(:id).last, photo, photo.photo_upload, Expense.order(:id).last].map(&:test_data)
    end
  end

  test "with the address of visitors too, nothing is a trial any more, also while a part is off" do
    Part[:mail_to_everybody].switch_off
    before, Rails.configuration.x.site_hosts = Rails.configuration.x.site_hosts, %w[new.example.com www.example.com]

    assert_empty marks_of_new_rows { use_every_form }.select { |_, some| some.include? true }

    Rails.configuration.x.site_hosts = %w[new.example.com]
    assert_predicate Part, :trying?
  ensure
    Rails.configuration.x.site_hosts = before
  end

  test "a subscription that was asked for in a trial has its mark, whenever it is confirmed" do
    Part[:mail_to_everybody].switch_off
    perform_enqueued_jobs { subscribe "merce@example.com" }
    Part[:mail_to_everybody].switch_on
    Subscription.delete_all
    confirm_subscription

    assert_equal [true, false], [Subscription.sole, contacts(:merce).reload].map(&:test_data)
  end

  test "a refusal that was a trial does not stand for a real one" do
    PhotoRefusal.create! name: "Núria Inventada", email_address: "nuria@example.com", source: "photo_page", test_data: true

    leaves(PhotoRefusal) { post_guarded photo_refusal_path, {photo_refusal: {name: "Núria Inventada", email_address: "nuria@example.com"}} }
    assert_no_difference(-> { PhotoRefusal.count }) { post_guarded photo_refusal_path, {photo_refusal: {name: "Núria Inventada", email_address: "nuria@example.com"}} }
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
    family = contact.join_or_begin_family
    assert_equal [true] * 3, [contact, contact.identity, family].map(&:test_data)

    Member.create! name: "Dolors Prova", email_address: "Dolors@example.com"
    assert_equal [false] * 3, [contact, contact.identity, family].map { it.reload.test_data }
  end

  test "whoever tried the site and is written in the list of an activity stays" do
    contact = Contact.of_visitor("dolors@example.com", name: "Dolors Prova", test_data: true)
    booking = booking(email_address: "dolors@example.com")
    assert booking.put_on_list(way: "cash", received_at: Date.current, seen: booking.price_now, by: members(:anna)), booking.errors.full_messages.to_sentence

    assert_equal [contact, false, false], [booking.contact, contact.reload.test_data, booking.test_data]
  end

  test "whoever is written in the list of an invented activity stays invented" do
    contact = Contact.of_visitor("dolors@example.com", name: "Dolors Prova", test_data: true)
    booking = booking(email_address: "dolors@example.com")
    booking.activity.update! test_data: true
    assert booking.put_on_list(way: "cash", received_at: Date.current, seen: booking.price_now, by: members(:anna)), booking.errors.full_messages.to_sentence

    assert_equal [contact, true], [booking.contact, contact.reload.test_data]
  end

  test "whoever tried the site and is put in a family by a member stays, and so does a family that gets a child" do
    sign_in members(:anna)
    contact = Contact.of_visitor("dolors@example.com", name: "Dolors Prova", test_data: true)
    post gestio_family_adults_path(families(:patufet)), params: {adult: {name: "Dolors Prova", email_address: "dolors@example.com"}}
    assert_equal [families(:patufet), false], contact.reload.then { [it.family, it.test_data] }

    tried = Contact.of_visitor("berta@example.com", name: "Berta Prova", test_data: true)
    family = tried.join_or_begin_family
    post gestio_family_children_path(family), params: {child: {name: "Pol Prova", birth_date: "2020-01-01"}}
    assert_equal [false] * 3, [tried.reload, family.reload, family.children.sole].map(&:test_data)
  end

  test "a child that is not saved leaves the family invented" do
    sign_in members(:anna)
    family = Contact.of_visitor("berta@example.com", name: "Berta Prova", test_data: true).join_or_begin_family
    post gestio_family_children_path(family), params: {child: {name: "", birth_date: "2020-01-01"}}

    assert_response :unprocessable_content
    assert family.reload.test_data
  end

  test "whoever tried the site and is corrected by a member, or gets another address, stays" do
    sign_in members(:anna)
    corrected, second = %w[dolors berta].map { Contact.of_visitor("#{it}@example.com", name: it.capitalize, test_data: true) }
    get edit_gestio_contact_path(corrected)
    patch gestio_contact_path(corrected), params: {contact: {email_address: "dolors"}, settings_read:}
    assert corrected.reload.test_data
    patch gestio_contact_path(corrected), params: {contact: {name: "Dolors Prova", roles: %w[teacher]}, settings_read:}
    post gestio_contact_addresses_path(second), params: {email_address: "altra@example.com"}

    assert_equal [false] * 4, [corrected, corrected.identity, second, second.identity].map { it.reload.test_data }
  end

  test "what the assistant reads of a message of a trial has the mark" do
    conversations(:question).update! test_data: true
    assert messages(:question).propose(:message_reading).test_data
  end

  test "a subject that somebody adds in a trial has the mark, and the person has not" do
    Part[:mail_to_everybody].switch_off
    contact = contacts(:merce)
    contact.subscriptions.delete_all
    secret = contact.identity.newsletter_secret
    leaves(Subscription) { patch preferences_path, params: {secret:, subjects: %w[classes], shown: %w[general], read: Consent.question(:newsletter).read} }
    assert_equal [true, false], [contact.reload.subscriptions.sole, contact].map(&:test_data)
  end

  test "a contact that is joined with a real one is real, whichever stays" do
    [true, false].each do |mark|
      kept, other = [mark, !mark].map.with_index { |test_data, number| Contact.for("joined-#{number}-#{mark}@example.com", name: "Dolors Prova", test_data:) }
      Contact::Merge.new(kept, other).call

      assert_equal [[false], false], [kept.reload.identities.map(&:test_data).uniq, kept.test_data]
    end
  end

  private

  # Every form of a visitor. Each one has to leave something, or this test would see nothing of it.
  def settings_read = css_select("form input[name=settings_read]").sole["value"]

  def use_every_form
    use_forms_of_a_writer
    leaves(Booking, Contact) { send_answers email_address: "ve@example.com" }
    leaves(Child, Family) { save_a_child }
  end

  def use_forms_of_a_writer
    leaves(Donation) { send_donation other_amount: "3000", email_address: address_of("nora") }
    leaves(ContactMessage) { post_guarded contact_message_path, {contact_message: {**WRITER, email_address: address_of("nuria"), body: "Bon dia!"}, consent: box(:data_abroad)} }
    leaves(ContactMessage) { post_guarded "/classes-de-catala/peticio", {class_request: {**WRITER, email_address: address_of("alumna"), phone: "090-0000-0000", level: "a2", kind: "private", times: "Dimarts"}, consent: box(:data_abroad)} }
    perform_enqueued_jobs only: CarryOutJob
    leaves(Announcement, Conversation) do
      post_guarded "/comunitat/peticio", {announcement_request: {**WRITER, email_address: address_of("entitat"), organization: "Llibreters Inventats", title: "Fira del llibre", body: "Fem una fira.", link: "", ends_on: 1.month.from_now.to_date.iso8601}, consent: box(:data_abroad)}
    end
    leaves(PhotoRefusal) { post_guarded photo_refusal_path, {photo_refusal: {name: "Núria Inventada", email_address: address_of("nuria")}} }
    leaves(SubscriptionRequest) { perform_enqueued_jobs { subscribe address_of("lectora") } }
    leaves(Subscription) { confirm_subscription }
  end

  def address_of(name) = @writer || "#{name}@example.com"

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
