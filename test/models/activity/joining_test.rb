require "test_helper"
require "support/photo_refusals"
require "support/sent_photos"

# What an activity has only one of, when two become one. The rest is in ImportMatchTest.
class Activity::JoiningTest < ActiveSupport::TestCase
  include PhotoRefusals
  include SentPhotos

  setup do
    everybody_allows_photos
    @walk, @anna = activities(:walk), members(:anna)
    @kept = Activity.create!(kind_name: "paid", starts_at: @walk.starts_at, ends_at: @walk.ends_at)
    @kept.save_draft "ca", seen: nil, by: nil, title: "Passejada nostra", blocks: [{kind: "text", body: "<p>Nostre</p>"}]
    @kept.give_address
    @gallery, @path = albums(:passejada), with_original(photos(:path))
  end

  test "a gallery moves as it is when the kept one has none, and visitors go on seeing it" do
    published_at = @gallery.published_at
    join
    assert_equal [@gallery, published_at, [@path]], @kept.album.then { [it, it.published_at, it.shown_photos.to_a] }
  end

  test "one that was invented and is joined with a real one is real, with its gallery and its folder" do
    [[@kept, false, true], [@kept, true, false]].each do |kept, ours, theirs|
      Activity.transaction(requires_new: true) do
        folder = Activity::Folder.of(@walk)
        kept.update_columns test_data: ours
        [@walk, @gallery, folder].each { it.update_columns test_data: theirs }
        receipt = receipt_of(ours ? kept : @walk)
        paid = Reimbursement.create!(contact: @anna.contact, state: "paid", paid_on: Date.current, paid_by: @anna, payment_method: "transfer", person: "Anna Prova", amount: 100, test_data: true)
        receipt.update_columns reimbursement_id: paid.id
        assert Activity::Joining.new(kept.reload, @walk.reload).call
        assert_equal [false] * 5, [kept, @gallery, folder, receipt, paid].map { it.reload.test_data }
        raise ActiveRecord::Rollback
      end
    end
  end

  test "two that were invented stay invented, and so does the receipt" do
    [@kept, @walk].each { it.update_columns test_data: true }
    receipt = receipt_of(@walk)
    join
    assert_equal [true, true], [@kept, receipt].map { it.reload.test_data }
  end

  test "a receipt that an outside group sent keeps the mark that it came with, whatever its activity is" do
    group = OutsideEntity.create!(name: "Colla de prova")
    link = group.personal_links.create!(task: "outside_expenses", person: "Pau Inventat", added_by: @anna, expires_at: 1.day.from_now)
    receipt = receipt_of(@walk).tap { it.update_columns outside_entity_id: group.id, personal_link_id: link.id, submitted_by_id: nil }
    join
    assert receipt.reload.test_data

    receipt.update_columns test_data: false
    receipt.reload.receipt.attach io: File.open(draw(300, 300)), filename: "rebut.jpg"
    receipt.update! activity: Activity.create!(kind_name: "free", starts_at: 1.day.from_now, ends_at: 2.days.from_now, test_data: true)
    assert_not receipt.test_data
    assert_raises(TestData::Deletion::Refused) { TestData::Deletion.new.run }
  end

  test "a gallery that was hidden with its activity does not appear with the kept one" do
    @kept.newest_edition("ca").publish(by: nil)
    @kept.update! announced_at: 1.day.ago, phase: "save_the_date"
    @walk.update! hidden_at: 1.day.ago
    join
    assert_predicate @kept, :visible?
    assert_equal [@gallery, nil, [], true], @kept.album.then { [it, it.published_at, it.shown_photos.to_a, @path.reload.in_gallery?] }
  end

  test "a photo that visitors saw waits while a guest of the other activity has to be looked for in it" do
    looked_at = new_photo(album: @gallery)
    [@path, looked_at].each { it.update_columns created_at: @walk.ends_at, in_gallery: true, published_at: @gallery.published_at, mark: "Foto: Dolors Prova", state: "done" }
    guest_of @walk, Contact.create!(name: "Pol Inventat")
    guest_of @kept, contacts(:merce)
    refusal = refuse(contact: contacts(:merce))
    PhotoCheck.create! activity: @walk, photo: looked_at, checked_by: @anna, people: ["PhotoRefusal/#{refusal.id}"]
    assert_empty PhotoCheck.missing([@path])
    join

    assert_equal [[looked_at], [@path]], [@kept.album.shown_photos.to_a, @kept.album.to_publish.to_a]
    assert_not @kept.album.publish(photo_ids: [@path.id], by: @anna)
  end

  test "neither does the kept gallery go on showing one where a guest of the other has to be looked for" do
    ours, shown = gallery_of_ours(photographer: nil)
    guest_of @kept, Contact.create!(name: "Pol Inventat")
    guest_of @walk, contacts(:merce)
    refuse contact: contacts(:merce)
    assert_empty PhotoCheck.missing([shown])
    join
    assert_equal [[], [@path, shown].sort_by(&:id)], [ours.shown_photos.to_a, ours.to_publish.to_a]
  end

  test "the board is asked once to look at a public text where a guest of the other may be, and the text stays" do
    guest_of @kept, contacts(:merce)
    guest_of @walk, Contact.create!(name: "Pol Inventat")
    %w[ca ja].each { public_text_with_photo it }
    refuse contact: contacts(:merce)
    assert_empty @walk.reload.live_texts_to_look_at
    join

    assert_equal %w[ca ja], @kept.live_texts_to_look_at.map(&:language).sort
    assert_equal [@kept], Task.undone.where(kind: Activity::LOOK_AT_TEXTS).map(&:subject)
  end

  test "nobody is asked when there is nobody to look for in the public texts" do
    guest_of @kept, contacts(:merce)
    public_text_with_photo "ca"
    join
    assert_predicate @kept.live_editions, :any?
    assert_not Task.exists?(kind: Activity::LOOK_AT_TEXTS)
  end

  test "the photos of a second gallery go into the kept one and wait, with the credit and the origin that they had" do
    ours, shown = gallery_of_ours(photographer: "Pau Inventat")
    held = new_photo(album: @gallery, held_at: Time.current)
    row = ImportedRecord.create!(source: "wix", outside_id: "album prova", record: @gallery)
    join

    assert_equal ours, @kept.album
    assert_equal [@path, held, shown].sort_by(&:id), ours.photos.in_order.to_a
    assert_equal [[shown], [@path]], [ours.shown_photos.to_a, ours.to_publish.to_a]
    assert_equal ["Dolors Prova", "Pau Inventat"], [@path, shown].map { it.reload.credit }
    assert_predicate held.reload, :held_at
    assert_not Album.exists?(@gallery.id)
    assert_equal [ours, nil], row.reload.then { [it.record, it.deleted_at] }
  end

  test "photos whose photographer nobody knows do not get the one of the kept gallery" do
    @gallery.update_columns photographer: nil
    ours, shown = gallery_of_ours(photographer: "Pau Inventat")
    sent = send_photo(from: sender(activity: @kept))
    EdgePurge.delete_all
    join

    assert_equal [nil, "Pau Inventat", nil], [@path, shown, sent].map { it.reload.credit }
    assert_nil ours.reload.photographer
    assert_nil sent.photographer
    assert_includes EdgePurge.pluck(:tag), Photo.edge_tag_of(@path.id)
  end

  test "the folder in Drive moves when the kept one has none" do
    folder = Activity::Folder.of(@walk)
    join
    assert_equal folder, @kept.drive_folder
  end

  test "of two folders in Drive both stay with their photos, and what waits for one that was never made goes into the kept one" do
    [true, false].each do |made|
      other = Activity.create!(kind_name: "paid", starts_at: @walk.starts_at, ends_at: @walk.ends_at)
      ours, theirs = [@kept, other].map { Activity::Folder.of it }
      theirs.update_columns drive_id: "made", state: "done" if made
      upload = send_photo(from: sender(activity: other)).photo_upload
      assert Activity::Joining.new(@kept.reload, other).call

      assert_equal ours, @kept.reload.drive_folder
      assert_nil theirs.reload.activity
      assert_equal (made ? theirs : ours), upload.reload.folder
    end
  end

  test "the photos for the report of the grant move, and those of the kept one stay when both have some" do
    sample = grant_samples(:walk)
    join
    assert_equal sample, @kept.grant_sample

    other = Activity.create!(kind_name: "paid", starts_at: @walk.starts_at, ends_at: @walk.ends_at)
    second = GrantSample.of(other)
    assert Activity::Joining.new(@kept, other).call
    assert_equal sample, @kept.reload.grant_sample
    assert_not GrantSample.exists?(second.id)
  end

  test "a video that was looked at in both is looked at once" do
    [@kept, @walk].each { PhotoCheck.create! activity: it, video: "youtube:prova", checked_by: @anna, people: [] }
    join
    assert_equal 1, @kept.photo_checks.where(video: "youtube:prova").count
  end

  test "a code that both have is one, with the uses of both, and the others move" do
    ours, theirs = [@kept, @walk].map do |activity|
      activity.ticket_codes.new(code: "VOLUNTARIS", price: 0, uses: 5, added_by: @anna).tap { it.save! validate: false }
    end
    other = @walk.ticket_codes.new(code: "MÚSICS", price: 0, uses: 5, added_by: @anna).tap { it.save! validate: false }
    guest_of @walk, contacts(:merce)
    attendee = @walk.bookings.sole.attendees.new(category: "adult", amount: 0, ticket_code: theirs).tap { it.save! validate: false }
    join

    assert_equal [ours, other].sort_by(&:id), @kept.ticket_codes.sort_by(&:id)
    assert_equal ours, attendee.reload.ticket_code
  end

  test "what is still to do stays, also when the other has done one of the kind" do
    done = Task.ask("Prova", kind: "recap", about: @kept)
    done.finish by: @anna
    undone = Task.ask("Prova", kind: "recap", about: @walk)
    join
    assert_equal [done, undone].sort_by(&:id), @kept.tasks.where(kind: "recap").sort_by(&:id)
  end

  test "the dates of one never end after the hours of the other" do
    day = Time.zone.local(2126, 3, 15)
    @kept.update! starts_at: day, ends_at: day.end_of_day, sign_up_closes_at: day + 20.hours
    @walk.update_columns phase: "save_the_date", starts_at: day + 10.hours, ends_at: day + 13.hours, sign_up_opens_at: day + 21.hours, pay_until: day + 10.hours, refund_until: day - 1.day
    join
    assert_equal [day + 10.hours, day + 13.hours, day + 13.hours, nil], [@kept.starts_at, @kept.ends_at, @kept.sign_up_closes_at, @kept.sign_up_opens_at]
    assert_equal [day + 10.hours, day - 1.day], [@kept.pay_until, @kept.refund_until]
  end

  test "dates of the other that are too late for ours are brought forward, or left out" do
    day = Time.zone.local(2126, 3, 15)
    @kept.update! starts_at: day + 10.hours, ends_at: day + 13.hours
    @walk.update_columns phase: "save_the_date", starts_at: day + 5.days, ends_at: day + 6.days, sign_up_opens_at: day + 2.days, sign_up_closes_at: day + 4.days, pay_until: day + 4.days
    join
    assert_equal [day + 13.hours, nil, day + 10.hours], [@kept.sign_up_closes_at, @kept.sign_up_opens_at, @kept.pay_until]
  end

  test "of a sign-up that would close before it opens, what ours says stays" do
    day = Time.zone.local(2126, 3, 15)
    @kept.update! starts_at: day + 10.hours, ends_at: day + 13.hours, sign_up_opens_at: day - 2.days
    @walk.update_columns phase: "save_the_date", starts_at: day + 10.hours, ends_at: day + 13.hours, sign_up_closes_at: day - 4.days
    join
    assert_equal [day - 2.days, nil], [@kept.sign_up_opens_at, @kept.sign_up_closes_at]
  end

  private

  def receipt_of(activity) = Expense.create!(submitted_by: @anna, activity:, test_data: true)

  def join
    assert Activity::Joining.new(@kept, @walk.reload).call
    @kept.reload
  end

  # Of the gallery, and taken once the activity had begun, so that only its guests can be in it.
  def public_text_with_photo(language)
    @path.update_columns created_at: @walk.ends_at
    @walk.save_draft(language, seen: @walk.newest_edition(language)&.mark, by: nil, title: "Passejada", blocks: [{kind: "picture", photo_id: @path.id}]).publish(by: nil)
  end

  def guest_of(activity, contact)
    activity.bookings.new(contact:, name: contact.name, state: "confirmed", confirmed_at: 1.day.ago, language: "ca").save! validate: false
  end

  def gallery_of_ours(photographer:)
    album = @kept.begin_gallery
    album.update!(photographer:)
    photo = ready_photo(album:)
    perform_enqueued_jobs { photo.update! in_gallery: true }
    photo.update_columns published_at: Time.current
    album.update! published_at: Time.current, published_by: @anna
    [album, photo]
  end
end
