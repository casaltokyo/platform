require "test_helper"
require "rake"
require "support/everything_kept"
require "support/patufets"
require "support/paying"
require "support/private_lists"
require "support/sample_photos"

class TestDataTest < ActiveSupport::TestCase
  include SamplePhotos
  include EverythingKept
  include Patufets
  include Paying
  include PrivateLists

  WORDS = ["Quimera", "quimera@example.com"]

  # Here the fixtures are what is real.
  setup do
    two_weeks_before_the_session
    TestData.tables.each { ApplicationRecord.connection.execute "UPDATE #{it} SET #{TestData::MARK} = 0" }
    Rails.application.load_tasks unless Rake::Task.task_defined?("test_data:delete")
  end

  test "each table says whether it can hold something invented" do
    assert_empty TestData::Deletion.unknown_tables, "Give the table the column test_data, or name it in TestData::Deletion"
    assert_empty (TestData::Deletion::PIECES.keys + TestData::Deletion::KEPT) - ApplicationRecord.connection.tables
    assert_empty (TestData::Deletion::PIECES.keys + TestData::Deletion::KEPT) & TestData.tables

    database = ApplicationRecord.connection
    database.create_table(:new_things, id: :string) { it.string :name }
    assert_equal %w[new_things], TestData::Deletion.unknown_tables
    assert_match "new_things", assert_raises(TestData::Deletion::Refused) { TestData::Deletion.new.run }.message
  ensure
    database.drop_table :new_things, if_exists: true
  end

  test "an invented family goes with its booking, its payment and its files, and what is real stays" do
    correction = corrections(:calcotada_title)
    watching_files do
      invent_a_family
      assert_equal ["identities.email_address", "files", "second copy"], kept(*WORDS) & ["identities.email_address", "files", "second copy"]
      real = -> { [Member, Post, Edition, Correction, Activity, Address, Block].map(&:count) }
      before = real.call
      merce = contacts(:merce).attributes

      assert_nobody_hears { TestData::Deletion.new.run }
      assert_equal before, real.call
      assert_equal [members(:anna), posts(:calcotada), correction, merce], [Member.find(members(:anna).id), Post.find(posts(:calcotada).id), Correction.find(correction.id), contacts(:merce).reload.attributes]
      assert_equal "refused", correction.reload.state
      assert_empty TestData.counts
      assert_empty ApplicationRecord.connection.execute("PRAGMA foreign_key_check")

      perform_enqueued_jobs { StoredFile.find_each(&:carry_out) }
      assert_empty kept(*WORDS)
    end
  end

  test "the real import brings afterwards what an invented one had with the same identifiers" do
    lists = {contacts: [old_contact("ona")], event_orders: [], submissions: [old_message("m1", "Bon dia", email: "ona@example.com")]}
    import_as_a_trial(**lists)
    assert there(:contact, "ona").test_data
    TestData::Deletion.new.run
    assert_not ImportedRecord.exists?(outside_id: "contact ona")

    counts = import_private(**lists)
    assert_equal [1, 1], counts.values_at(:contacts_new, :readers_new)
    assert_equal [false, false], [there(:contact, "ona"), there(:contact, "ona").conversations.sole].map(&:test_data)
  end

  test "whoever tried the site and is in the old one stays, and only what they tried goes" do
    contact = Contact.for("ona@example.com", name: "Ona Prova", test_data: true)
    tried = Conversation.begin_with("Una prova", contact:, email_address: "ona@example.com", name: "Ona", language: "ca", test_data: true)
    import_private contacts: [old_contact("ona")]
    assert_equal contact, there(:contact, "ona")

    TestData::Deletion.new.run
    assert_equal [false, false], [contact, identity = Identity.find_by!(email_address: "ona@example.com")].map { it.reload.test_data }
    assert_equal contact, identity.contact
    assert_not Conversation.exists?(tried.id)
  end

  test "a real payment for something invented stops it, and nothing is deleted" do
    invent_a_family
    @booking.payments.sole.update_columns test_data: false
    before = TestData.counts

    error = assert_raises(TestData::Deletion::Refused) { TestData::Deletion.new.run }
    assert_match(/1 in "payments" without the mark/, error.message)
    assert_equal before, TestData.counts
    assert Payment.exists?(payable: @booking)
  end

  test "a page that shows an invented photo stops it by its address, and an archived text does not" do
    post = posts(:calcotada)
    photo = new_photo(test_data: true)
    write = ->(blocks) { post.save_draft("ca", seen: post.reload.newest_edition("ca").mark, by: nil, title: "Calçotada", blocks:).publish(by: nil) }
    assert write.call([{kind: "picture", photo_id: photo.id}])
    assert_match "Post #{post.path}", assert_raises(TestData::Deletion::Refused) { TestData::Deletion.new.run }.message

    assert write.call([{kind: "text", body: "<p>Sense foto</p>"}])
    TestData::Deletion.new.run
    assert_not Photo.exists?(photo.id)
  end

  test "a poster that was invented is not taken from a real post" do
    posts(:calcotada).update! poster: new_photo(test_data: true)
    assert_match(/"posts" without the mark/, assert_raises(TestData::Deletion::Refused) { TestData::Deletion.new.run }.message)
  end

  test "somebody real in an invented family stays, without the family" do
    jordi = contacts(:jordi)
    family = Family.create!(test_data: true)
    jordi.update_columns family_id: family.id

    TestData::Deletion.new.run
    assert_not Family.exists?(family.id)
    assert_nil jordi.reload.family_id
  end

  test "the place that somebody invented had goes to whoever waits for it" do
    activity = activities(:castells)
    activity.update! places: 1
    invented = session_confirmed(@pau).tap { mark it, *it.attendees }
    waiting = booking_of(@nil, by: contacts(:jordi)).tap { assert it.wait, it.errors.full_messages.to_s }

    TestData::Deletion.new.run
    assert_not Booking.exists?(invented.id)
    assert_equal "offered", waiting.reload.state
  end

  test "what belongs to something invented is invented" do
    contact = Contact.create!(name: "Ona Prova", test_data: true)
    album = Album.create!(name: "Prova", test_data: true)
    activity = Activity.create!(kind_name: "free", starts_at: 1.day.from_now, ends_at: 2.days.from_now, test_data: true)
    expense = Expense.begin_with(upload(draw(300, 300)), by: members(:anna)).tap { it.update! activity_choice: activity.id }
    pieces = [new_photo(album:), Family.create!(test_data: true).children.create!(name: "Pol Inventat", birth_date: "2020-01-01"), expense,
      Conversation.begin_with("Hola", contact:, email_address: "ona@example.com", name: "Ona", language: "ca"), activity.personal_links.create!(task: "photo_sending", person: "Tothom", added_by: members(:anna), expires_at: 1.day.from_now)]
    assert_equal [true] * 5, pieces.map { it.reload.test_data }
    assert_not new_photo.test_data
  end

  test "the command shows what would go, deletes it and names the folders that are left in Drive" do
    assert_equal "There is nothing invented.\n", output_of("look")
    invent_a_family
    activity = Activity.create!(kind_name: "free", starts_at: 1.day.from_now, ends_at: 2.days.from_now, test_data: true)
    Activity::Folder.of(activity).update_columns drive_id: "abc", name: "2027.01 Quimera"

    assert_match(/- bookings: 1\n/, output_of("look"))
    assert Booking.exists?(@booking.id)
    assert_match(/- bookings: 1\n.*- 2027\.01 Quimera\n.*repeat both imports/m, output_of("delete"))
    assert_equal "There is nothing invented.\n", output_of("delete")
  end

  test "the command says what stands in the way" do
    invent_a_family
    @booking.payments.sole.update_columns test_data: false
    _, words = capture_io { assert_raises(SystemExit) { Rake::Task["test_data:delete"].execute } }
    assert_match(/\ANothing was deleted\. .*payments/m, words)
    shown, words = capture_io { assert_raises(SystemExit) { Rake::Task["test_data:look"].execute } }
    assert_match "- bookings: 1", shown
    assert_match "cannot go yet", words
  end

  private

  def mark(*records) = records.each { it.update_columns test_data: true }

  def invent_a_family
    family = Family.create!(test_data: true)
    parent = Contact.for("quimera@example.com", name: "Quimera Prova", language: "ca", family:, test_data: true)
    child = family.children.create!(name: "Pol Quimera", birth_date: "2019-05-05", allergies: "Quimera", photos_allowed: true)
    @booking = booking_of(child, by: parent, test_data: true)
    assert @booking.take_places, @booking.errors.full_messages.to_s
    assert @booking.confirm(way_to_pay: "cash"), @booking.errors.full_messages.to_s
    assert @booking.money_came(way: "cash", received_at: Time.current, seen: @booking.total, by: members(:anna))
    Current.reset
    expense = Expense.begin_with(upload(draw(300, 300), name: "quimera Quimera.jpg"), by: members(:anna)) { it.update! test_data: true }
    file = SiteFile.create!(upload: upload(in_file("quimera.pdf") { File.write it, "%PDF-1.4 Quimera" }), test_data: true)
    perform_enqueued_jobs { StoredFile.find_each(&:carry_out) }
    assert_equal [true] * 6, [parent.identity, child, @booking.payments.sole, *@booking.attendees, expense, file].map { it.reload.test_data }
  end

  def import_as_a_trial(**lists)
    Fake::WixGateway.private_lists = {labels: Fake::WixGateway::LABELS, email_subscriptions: lists[:contacts].pluck("primaryEmail"), plan_orders: [], shop_orders: [], payments: [], **lists}
    in_folder({}) { |folder| Wix::Private::Importer.new(gateway: WixGateway.current(part: nil), folder:, test_data: true).run }
  end

  def assert_nobody_hears
    clear_enqueued_jobs
    Fake::PostmarkGateway.sent.clear
    told = -> { [Task, SuppressionUpdate, Refund, BoardNotice].flat_map { |model| model.all.map(&:to_gid) } }
    before = told.call
    yield
    assert_empty told.call - before
    assert_empty Fake::PostmarkGateway.sent
    assert_empty enqueued_jobs.pluck("job_class").uniq - %w[EdgePurgeJob StoredFileJob CarryOutJob]
  end

  def output_of(task) = capture_io { Rake::Task["test_data:#{task}"].execute }.first
end
