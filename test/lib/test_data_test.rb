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

  # Tests have no Litestream, which adds these to the database of the server.
  test "the tables of the program that copies the database stop neither the deletion nor the count of a move" do
    database = ApplicationRecord.connection
    %w[_litestream_lock _litestream_seq].each { |table| database.create_table(table) { it.integer :seq } }

    assert_empty TestData::Deletion.new.look.last
    assert_empty Rehearsal.count.grep(/litestream/)
  ensure
    %w[_litestream_lock _litestream_seq].each { database.drop_table it, if_exists: true }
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
    import_private(test_data: true, **lists)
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

  test "a text of the old site that waits for a member and shows an invented photo stops it" do
    waiting = imported_records(:notice)
    waiting.update! theirs: {title: "Una altra", blocks: [{kind: "picture", photo_id: new_photo(test_data: true).id}]}

    assert_match "(theirs): #{waiting.record.model_name.human} #{waiting.record.path}", assert_raises(TestData::Deletion::Refused) { TestData::Deletion.new.run }.message
  end

  test "the menu forgets the page of something invented" do
    activity = Activity.create!(kind_name: "free", starts_at: 1.day.from_now, ends_at: 2.days.from_now, test_data: true)
    activity.move_to "/activitats/quimera"
    activity.save_draft("ca", seen: nil, by: nil, title: "Quimera", blocks: [{kind: "text", body: "<p>Hola</p>"}])
    assert activity.enter("details", by: nil), activity.errors.full_messages.to_s
    entry = MenuEntry.create!(area: "menu", link: "/activitats/quimera", name_ca: "Quimera", name_ja: "Quimera")
    assert entry.reachable_from

    TestData::Deletion.new.run
    assert_nil entry.reload.reachable_from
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

  test "what was joined to somebody invented later stays real, and so does whoever they are" do
    real, tried = contacts(:jordi), Contact.for("ona@example.com", name: "Ona Prova", test_data: true)
    conversation = Conversation.begin_with("Una pregunta", contact: real, email_address: "jordi@example.com", name: "Jordi", language: "ca")
    Contact::Merge.new(tried, real).call

    TestData::Deletion.new.run
    assert_equal tried, conversation.reload.contact
    assert_not tried.reload.test_data
  end

  test "a photo that a real gallery brought to an invented one stays real when it is edited" do
    photo = new_photo
    photo.album.update_columns test_data: true
    photo.reload.update! photographer: "Anna Prova"
    assert_not photo.test_data
  end

  test "a receipt is as invented as its activity, also when that is corrected" do
    invented = Activity.create!(kind_name: "free", starts_at: 1.day.from_now, ends_at: 2.days.from_now, test_data: true)
    expense = Expense.begin_with(upload(draw(300, 300)), by: members(:anna))
    assert_not expense.test_data
    expense.update! activity_choice: invented.id
    assert expense.test_data
    expense.update! activity_choice: activities(:walk).id
    assert_not expense.test_data

    expense.update! issued_on: Date.current, activity_choice: invented.id
    expense.update! activity_choice: "running"
    assert_not expense.test_data

    TestData::Deletion.new.run
    assert Expense.exists?(expense.id)
  end

  test "what the assistant read of a receipt has the mark that the receipt has now" do
    invented = Activity.create!(kind_name: "free", starts_at: 1.day.from_now, ends_at: 2.days.from_now, test_data: true)
    expense = Expense.begin_with(upload(draw(300, 300)), by: members(:anna))
    reading = expense.proposals.first || expense.propose(:receipt_reading)
    assert_not reading.test_data
    expense.update! activity_choice: invented.id
    assert reading.reload.test_data
    TestData::Deletion.new.run
    assert_not Expense.exists?(expense.id)
  end

  test "what was owed only for something invented is owed no more" do
    contact = members(:anna).contact
    owed = Reimbursement.create!(contact:, state: "pending")
    Expense.begin_with(upload(draw(300, 300)), by: members(:anna)).tap { it.update! test_data: true }.update_columns reimbursement_id: owed.id
    other = Reimbursement.create!(contact: contacts(:merce), state: "pending")
    [true, false].each { |test_data| Expense.create!(submitted_by: members(:anna), test_data:).update_columns reimbursement_id: other.id }
    paid = Reimbursement.create!(contact:, state: "paid", paid_on: Date.current, paid_by: members(:anna), payment_method: "transfer", person: "Anna Prova", amount: 100)
    Expense.create!(submitted_by: members(:anna), test_data: true).update_columns reimbursement_id: paid.id
    shown = TestData::Deletion.new.look.first
    assert_equal 1, shown["reimbursements"]
    assert_equal shown, TestData::Deletion.new.run.first
    assert_equal [false, true, true], [owed, other, paid].map { Reimbursement.exists?(it.id) }
  end

  test "an invented photo among those of a report stops it, by the identifier in the list" do
    photo = new_photo(test_data: true)
    GrantSample.of(activities(:walk)).update_columns photo_ids: [photo.id]
    assert_match(/1 in "grant_samples" without the mark/, assert_raises(TestData::Deletion::Refused) { TestData::Deletion.new.run }.message)
  end

  test "an incident of a job about something invented goes, and any other stays" do
    contact = Contact.create!(name: "Ona Prova", test_data: true)
    about = ->(key, record) { Incident.create!(key:, kind: "job", reason: "x", job: {arguments: [{_aj_globalid: record.to_gid.to_s}]}) }
    invented, real = about.call("a", contact), about.call("b", contacts(:merce))

    TestData::Deletion.new.run
    assert_equal [false, true], [invented, real].map { Incident.exists?(it.id) }
  end

  test "a file that something real has too stays" do
    real = with_original(photos(:hill))
    copy = new_photo(test_data: true).tap { it.original_attachment.update_columns blob_id: real.original.blob.id }
    TestData::Deletion.new.run

    assert_not Photo.exists?(copy.id)
    assert_not EdgePurge.exists?(tag: StoredFile.edge_tag_of(real.original.blob.key))
    assert StoredFile.on_disk?(real.reload.original.blob)
  end

  test "visitors do not see a public file that went" do
    poster = SiteFile.create!(upload: upload(in_file("cartell.pdf") { File.write it, "%PDF-1.4" }), test_data: true)
    blob = ActiveStorage::Attachment.find_by!(record: poster).blob
    assert_equal StoredFile::PUBLIC, blob.service_name
    TestData::Deletion.new.run
    assert EdgePurge.exists?(tag: StoredFile.edge_tag_of(blob.key))
  end

  test "a lesson that a teacher marked with a link of the trial stays" do
    link = contacts(:roger).links_to_tasks.create!(task: "lessons", person: "Roger", added_by: members(:anna), expires_at: 1.day.from_now, test_data: true)
    pack = LessonPack.new(contact: contacts(:elna), teacher: contacts(:roger), state: "paid", language: "ca", name_ca: "Prova", name_ja: "Prova", price: 1, lesson_count: 2, expires_on: 1.month.from_now).tap { it.save!(validate: false) }
    lesson = pack.lessons.new(given_on: Date.current, personal_link: link).tap { it.save!(validate: false) }
    TestData::Deletion.new.run
    assert_nil lesson.reload.personal_link_id
  end

  test "whoever looked for people in an invented video leaves nothing" do
    video = SiteFile.create!(upload: upload(in_file("video.pdf") { File.write it, "%PDF-1.4" }), test_data: true)
    check = PhotoCheck.new(activity: activities(:walk), video: video.id, checked_by: members(:anna), people: []).tap { it.save!(validate: false) }
    TestData::Deletion.new.run
    assert_not PhotoCheck.exists?(check.id)
  end

  test "the calendars, the menu and the lists of who waits follow, and all of it is undone when one of them fails" do
    invent_a_family
    asked = 0
    stub_singleton(GoogleCalendar, :ask, -> { asked += 1 }) { TestData::Deletion.new.run }
    assert_equal 1, asked

    invented = Contact.create!(name: "Ona Prova", test_data: true)
    assert_raises(RuntimeError) { stub_singleton(GoogleCalendar, :ask, -> { raise "no" }) { TestData::Deletion.new.run } }
    assert_raises(RuntimeError) { stub_singleton(EdgePurge, :ask, -> { raise "no" }) { TestData::Deletion.new.run } }
    assert Contact.exists?(invented.id)
  end

  test "the folders in Drive that keep a photo of a trial are named" do
    walk = activities(:walk)
    folder = Activity::Folder.of(walk).tap { it.update_columns drive_id: "abc", name: "2027.01 Passejada" }
    photo = PhotoUpload.receive(upload(draw(60, 40)), from: walk.open_photo_link(by: members(:anna)).photo_senders.create!(name: "Pau Inventat"))
    mark photo, photo.photo_upload.tap { it.update_columns drive_id: "def" }

    assert_match "still have photos that somebody sent in a trial. Delete them there:\n- 2027.01 Passejada: 1\n", output_of("delete")
    assert Activity::Folder.exists?(folder.id)
  end

  test "whoever sent photos in a trial goes with what they accepted" do
    sender = activities(:walk).open_photo_link(by: members(:anna)).photo_senders.create!(name: "Pau Inventat")
    asked = Consent.missing(:data_abroad)
    assert Consent.give(sender, asked, answer: Consent.read_in(asked), form: "photos")
    mark sender

    assert_difference -> { PhotoSender.count } => -1, -> { Consent.count } => -1 do
      TestData::Deletion.new.run
    end
  end

  test "what belongs to something invented is invented" do
    album = Album.create!(name: "Prova", test_data: true)
    activity = Activity.create!(kind_name: "free", starts_at: 1.day.from_now, ends_at: 2.days.from_now, test_data: true)
    expense = Expense.begin_with(upload(draw(300, 300)), by: members(:anna)).tap { it.update! activity_choice: activity.id }
    pieces = [new_photo(album:), Family.create!(test_data: true).children.create!(name: "Pol Inventat", birth_date: "2020-01-01"), expense,
      activity.personal_links.create!(task: "photo_sending", person: "Tothom", added_by: members(:anna), expires_at: 1.day.from_now)]
    assert_equal [true] * 4, pieces.map { it.reload.test_data }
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

  def stub_singleton(object, name, body)
    object.singleton_class.alias_method :before_stub, name
    object.define_singleton_method(name) { |*| body.call }
    yield
  ensure
    object.singleton_class.alias_method name, :before_stub
    object.singleton_class.remove_method :before_stub
  end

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
