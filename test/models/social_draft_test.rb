require "test_helper"
require "support/sample_bookings"
require "support/sample_photos"

class SocialDraftTest < ActiveSupport::TestCase
  include SampleBookings
  include SamplePhotos

  setup do
    @anna = members(:anna)
    @activity = activities(:chestnuts)
    @post = social_posts(:chestnuts)
  end

  test "announcing the date and publishing the details prepare a text for each network in each language" do
    activity = new_activity
    assert_empty activity.social_posts

    assert activity.enter("save_the_date", by: @anna)
    assert_equal %w[facebook instagram x].product(%w[ca ja]), activity.reload.social_post.drafts.map { [it.network, it.language] }.sort
    assert activity.enter("details", by: @anna)
    assert activity.enter("details", by: @anna)
    assert_equal %w[save_the_date details], activity.social_posts.reload.map(&:phase)
    travel_to activity.ends_at
    assert activity.enter("recap", by: @anna)
    assert_equal "recap", activity.reload.social_post.phase
  end

  test "a session for children, a course and a meeting prepare none, and neither does a refused phase" do
    %w[session course].each do |kind_name|
      activity = new_activity(kind_name:)
      assert activity.enter("details", by: @anna)
      assert_not activity.can_have_social_post?
      assert_nil activity.prepare_social_post
      assert_empty activity.social_posts.reload, kind_name
    end
    assert_nil activities(:board_meeting).prepare_social_post
    activity = new_activity(price: nil)
    assert_not activity.enter("details", by: @anna)
    assert_empty activity.social_posts.reload
  end

  test "the text comes from the activity in the language of each, and follows it until somebody writes" do
    write_text "ca", "<p>Porta un davantal.</p>"
    text = draft("facebook", "ca").words

    assert_equal <<~TEXT.strip, text
      Castanyada

      divendres, 1 de novembre de 2126, 16:00 – 22:00
      Sala del Parc
      Preu: Adult (18+) 3.000 ¥, Menor (6-17) 1.500 ¥, Infant (0-5) Gratuït

      Porta un davantal.

      La inscripció està oberta. Es tanca el dimarts, 29 d'octubre de 2126, 23:59.

      http://example.com/activitats/castanyada-2126
    TEXT
    japanese = draft("facebook", "ja").words
    ["焼き栗の会", "2126年11月1日", "料金：大人（18歳以上） 3,000円", "http://example.com/ja/activitats/castanyada-2126"].each { assert_includes japanese, it }

    rates(:chestnuts_adult).update! price: 3500
    @activity.update! ends_at: @activity.ends_at + 1.hour
    assert_match(/16:00 – 23:00.*3\.500 ¥/m, draft("facebook", "ca").words)
  end

  test "each phase says what is known then" do
    activity = new_activity
    activity.enter("save_the_date", by: @anna)
    words = SocialDraft.find_by!(social_post: activity.social_posts.sole, network: "facebook", language: "ca").words
    assert_includes words, "Reserva't el dia!"
    assert_no_match(/Preu|inscripció/, words)

    activities(:walk).prepare_social_post
    assert_equal "Passejada d'hivern\n\nVam caminar pel parc.\n\n#{activities(:walk).page_url("ca")}", activities(:walk).social_post.drafts.find { it.language == "ca" }.words

    activities(:dinner).update! phase: "details"
    activities(:dinner).prepare_social_post
    assert_includes activities(:dinner).social_post.drafts.first.words, "L'activitat és gratuïta."
  end

  test "a language without a published text has the title of the other and no words of it" do
    activity = activities(:dinner)
    write_text("ca", "<p>Porteu gana.</p>", activity:)
    activity.prepare_social_post
    japanese = activity.social_post.drafts.find { it.language == "ja" }

    assert_not japanese.translated?
    assert_includes japanese.words, "Sopar de germanor"
    assert_not_includes japanese.words, "Porteu gana"
  end

  test "all the texts fit their network, however long the title and the page are" do
    [["Una castanyada extraordinàriament llarga " * 5, "Vine a passar la tarda amb nosaltres. " * 60], ["とても長い題名の焼き栗の会" * 15, "みなさまのお越しをお待ちしています。" * 90]].each do |title, words|
      %w[ca ja].each { write_text it, "<p>#{words}</p>", title: title.first(200).strip }
      SocialDraft.find_each do |draft|
        left = draft.network_of.left_in(draft.words)
        assert_operator left, :>=, 0, "#{draft.network} #{draft.language}" if left
        assert_operator draft.words.length, :<, 1_200
        assert draft.words.end_with?(@activity.page_url(draft.language))
        assert_includes draft.words, "…" unless draft.network == "x"
      end
      x = draft("x", "ca").words
      assert_match(/16:00/, x)
      assert_no_match(/¥/, x)
      assert_operator x.lines.first.length, :>, 100
    end
  end

  test "on X the first words of the page take the room that is left" do
    write_text "ca", "<p>#{"Vine a passar la tarda amb nosaltres. " * 20}</p>"
    @activity.rates.where.not(category: "adult").destroy_all
    @activity.update! venue: nil
    words = draft("x", "ca").words

    assert_match(/Vine a passar la tarda.*…/, words)
    assert_includes 0..12, draft("x", "ca").network_of.left_in(words)
  end

  test "a text that somebody wrote stays, and is told when the activity says something else" do
    draft = draft("x", "ca")
    assert_equal({text: nil, written_from: nil}, SocialDraft.typed(draft.words.gsub("\n", "\r\n"), mark: draft.mark_of_activity))
    draft.update! SocialDraft.typed(" Vine!\r\n\r\nPorta gana. ", mark: draft.mark_of_activity)
    assert_equal ["Vine!\n\nPorta gana.", false], [draft.words, draft.outdated?]

    @activity.update! ends_at: @activity.ends_at + 1.hour
    assert_equal ["Vine!\n\nPorta gana.", true], draft("x", "ca").then { [it.words, it.outdated?] }
  end

  test "what was posted is kept as it was, once, and can be undone" do
    draft = draft("instagram", "ca")
    words = draft.words
    assert draft.mark_posted(photo_id: photos(:poster).id, by: @anna)
    @activity.update! ends_at: @activity.ends_at + 1.hour
    draft = draft("instagram", "ca")
    posted_at = draft.posted_at
    travel(1.minute) { assert draft.mark_posted(photo_id: nil, by: members(:bernat)) }

    assert_equal [words, @anna, photos(:poster), posted_at, false], [draft.words, draft.posted_by, draft.photo, draft.posted_at, draft.outdated?]
    assert_not draft.update(text: "Un altre")
    assert draft.reload.unmark_posted
    assert_equal [false, nil, nil], [draft.posted?, draft.photo, draft.posted_by]
  end

  test "a text that nobody wrote follows the activity again when it was not posted, and one that somebody wrote stays" do
    automatic, written = draft("x", "ca"), draft("x", "ja")
    written.update! SocialDraft.typed("Escrit", mark: written.mark_of_activity)
    [automatic, written].each { it.mark_posted(photo_id: nil, by: @anna) }
    assert_equal automatic.from_activity, automatic.text

    [automatic, written].each { assert it.unmark_posted }
    assert_equal [nil, false], [automatic.text, automatic.outdated?]
    assert_equal ["Escrit", false], [written.text, written.outdated?]
  end

  test "a photo that is deleted has to be taken down from where it was posted, and only from there" do
    posted, other, never = draft("instagram", "ca"), draft("x", "ca"), draft("facebook", "ca")
    posted.mark_posted(photo_id: photos(:hill).id, by: @anna)
    other.mark_posted(photo_id: photos(:poster).id, by: @anna)
    @post.update! photo_id: photos(:hill).id
    photos(:hill).destroy!

    assert_equal [posted], SocialDraft.to_take_down.to_a
    task = Task.undone.find_by!(kind: SocialDraft::TAKEDOWN)
    assert_equal [posted, "Esborra una foto publicada a Instagram: #{@activity.name}"], [task.subject, task.name]
    assert_equal [false, false], [other, never].map { it.reload.to_take_down? }
    assert_nil @post.reload.photo_id
    assert_equal photos(:poster), @post.picture

    assert_not posted.reload.unmark_posted
    assert_not @activity.reload.destroy
    assert_match(/en una xarxa social/, @activity.errors[:base].sole)
    assert posted.take_down(by: @anna)
    assert_not posted.take_down(by: members(:bernat))
    assert_equal @anna, posted.reload.taken_down_by
    assert task.reload.done?
    assert task.take_back
    assert_equal [posted], SocialDraft.to_take_down.to_a
    assert task.finish(by: members(:bernat))
    assert_equal members(:bernat), posted.reload.taken_down_by
    assert_empty SocialDraft.to_take_down

    assert_not @activity.reload.destroy, "the photo of the other one is still out there"
    assert other.unmark_posted
    assert @activity.reload.destroy
  end

  test "an album that is deleted leaves the request too, and so does a photo that went before somebody said that it was posted" do
    draft("instagram", "ca").mark_posted(photo_id: photos(:hill).id, by: @anna)
    late, gone = draft("instagram", "ja"), photos(:hill).id
    Post.update_all poster_id: nil
    Activity.update_all poster_id: nil
    photos(:hill).album.destroy!
    late.mark_posted(photo_id: gone, by: @anna)

    assert_equal %w[ca ja], SocialDraft.to_take_down.map(&:language).sort
  end

  test "the picture is the one that was chosen, or else the poster, or the first photo of a recap" do
    everybody_allows_photos
    assert_equal photos(:poster), @post.picture
    @post.update! photo_id: photos(:sun).id
    assert_equal photos(:sun), @post.picture
    photos(:sun).update_columns held_at: Time.current
    assert_equal photos(:poster), SocialPost.find(@post.id).picture

    walk = activities(:walk)
    walk.update! poster: photos(:poster)
    walk.prepare_social_post
    assert_nil walk.social_post.picture
    walk.save_draft("ca", seen: walk.newest_edition("ca").mark, by: @anna, title: "Passejada", blocks: [{kind: "picture", photo_id: photos(:hill).id, size: "wide"}]).publish(by: @anna)
    assert_equal photos(:hill), Activity.find(walk.id).social_post.picture
  end

  test "nobody has to look at a picture when nobody has refused" do
    everybody_allows_photos
    assert_not @post.photo_check.needed?
    assert @post.picture_ready?
  end

  test "a refusal stops the picture, also one that comes after it was chosen and looked at" do
    everybody_allows_photos
    taken_there photos(:poster), photos(:hill)
    @activity.update! asks: %w[photos]
    booking = confirmed(people: [{category: "adult", name: "Dolors Prova"}])
    assert @post.picture_ready?

    first = refuse(name: "Dolors Prova", contact: booking.contact, email_address: booking.email_address)
    refuse name: "Algú que no ve"
    assert_equal ["PhotoRefusal/#{first.id}"], fresh_check.missing.map(&:key)
    assert_not SocialPost.find(@post.id).picture_ready?

    PhotoCheck.pass(@activity, @post.picture, ["PhotoRefusal/#{first.id}", "Member/x"], by: @anna)
    assert_equal ["PhotoRefusal/#{first.id}"], PhotoCheck.sole.people
    assert SocialPost.find(@post.id).picture_ready?
    second = refuse(name: "dolors  próva")
    assert_equal ["PhotoRefusal/#{second.id}"], fresh_check.missing.map(&:key)
    PhotoCheck.pass(@activity, @post.picture, ["PhotoRefusal/#{second.id}"], by: @anna)
    assert_equal [first, second].map { "PhotoRefusal/#{it.id}" }, PhotoCheck.sole.people
    assert_not fresh_check.needed?

    @post.update! photo_id: photos(:hill).id
    assert_equal 2, fresh_check.missing.size
    PhotoRefusal.find_each { it.lift by: @anna }
    assert_not fresh_check.needed?
  end

  test "a refusal with only an address is found among those who booked and the adults of their family" do
    everybody_allows_photos
    taken_there photos(:poster)
    family = families(:patufet)
    contact = family.contacts.first
    other = Contact.create!(name: "Mercè Prova", language: "ca", family:)
    other.identities << Identity.for("merce@example.com")
    @activity.update! asks: %w[photos]
    confirmed(people: [{category: "adult", name: "Dolors"}], email_address: contact.email_address)
    refuse name: "Un altre nom", email_address: contact.email_address
    refuse name: "Encara un altre", email_address: "merce@example.com"
    refuse name: "Algú que no ve", email_address: "ningu@example.com"

    assert_equal [["Encara un altre", :refused], ["Un altre nom", :refused]], refusals.sort
  end

  test "the bookings say which children cannot appear" do
    everybody_allows_photos
    taken_there photos(:poster), photos(:hill)
    @activity.update! asks: %w[photos]
    people = [{category: "adult", name: "Dolors", photos_allowed: false}, {category: "minor", name: "Nil", photos_allowed: true}, {category: "infant", name: "Ona"}, {category: "minor", name: "Jan"}]
    booking = confirmed(people:)
    booking.attendees.find { it.name == "Jan" }.update! cancelled_at: Time.current
    held(people: [{category: "minor", name: "Pol"}])

    assert_equal [["Dolors", :refused], ["Dolors", :refused], ["Jan", :refused], ["Ona", :child], ["Ona", :refused]], refusals.sort
  end

  test "a child without an answer counts, in the family or in the booking, unless it is one of the family with a yes" do
    everybody_allows_photos
    taken_there photos(:poster), photos(:hill)
    family = families(:patufet)
    contact = family.contacts.first
    family.children.update_all photos_allowed: true
    @activity.update! asks: %w[children]
    booking = confirmed(people: [{category: "minor", name: "Pau", age: 7}, {category: "infant", name: "laia  inventada", age: 3}], email_address: contact.email_address)
    assert_equal contact, booking.contact
    assert_empty refusals

    ["Pau Convidat", "Inventat"].each do |guest|
      booking.attendees.first.update! name: guest
      assert_equal [[guest, :child]], refusals
    end
    booking.attendees.first.update! name: "Pau"
    second = booking.attendees.first.dup.tap(&:save!)
    assert_equal [["Pau", :child]], refusals
    second.destroy!
    child = children(:pau)
    child.update! photos_allowed: nil
    assert_includes refusals, [child.name, :child]
    child.update! photos_allowed: false
    assert_includes refusals, [child.name, :child]
  end

  test "somebody without a name can be anybody who ever refused, and a child of the family is asked about" do
    everybody_allows_photos
    taken_there photos(:poster)
    booking = confirmed(people: [{category: "adult", name: "Dolors Prova"}, {category: "minor", name: "Pau"}], email_address: families(:patufet).contacts.first.email_address)
    assert_equal [nil, nil], booking.attendees.map(&:name)
    assert_equal [[nil, :child]], refusals

    refuse name: "Algú altre", email_address: "ningu@example.com"
    assert_equal [["Algú altre", :refused], [nil, :child]], refusals
    booking.attendees.each { it.update! cancelled_at: Time.current }
    assert_empty refusals
  end

  test "without any booking it can be anybody who ever refused" do
    everybody_allows_photos
    refuse name: "Dolors Prova"
    taken_there photos(:poster)
    assert_equal [["Dolors Prova", :refused]], refusals
  end

  test "a photo from before the activity can show anybody who ever refused, and any child without a yes" do
    everybody_allows_photos
    @activity.update! asks: %w[photos]
    confirmed(people: [{category: "minor", name: "Jan", photos_allowed: false}])
    refuse name: "Dolors Prova"
    children(:laia).update! photos_allowed: nil
    taken_there photos(:hill)

    assert_equal [["Dolors Prova", :refused], ["Jan", :child], ["Jan", :refused], ["Laia Inventada", :child]], refusals.uniq.sort
    assert_not_includes refusals(photos(:hill)), ["Dolors Prova", :refused]
    assert_not_includes refusals(photos(:hill)), ["Laia Inventada", :child]
  end

  test "a child who came to an earlier activity without a yes can be in a photo from after it" do
    everybody_allows_photos
    walk = activities(:walk)
    walk.update_columns starts_at: 1.month.from_now, ends_at: 1.month.from_now + 2.hours
    @activity.update! asks: %w[children]
    booking = confirmed(people: [{category: "minor", name: "Nil", age: 7}, {category: "adult", name: "Dolors"}])
    booking.update_columns activity_id: walk.id
    assert_empty refusals

    photos(:poster).update_columns created_at: walk.starts_at + 1.day
    assert_equal [["Nil", :child]], refusals
    booking.attendees.first.update! photos_allowed: true
    assert_empty refusals
  end

  test "the list holds what there is to post now" do
    walk, dinner = activities(:walk, :dinner)
    [walk, dinner].each(&:prepare_social_post)
    travel_to walk.ends_at + 1.week
    assert_equal [walk, @activity, dinner], SocialPost.current.map(&:activity)
    travel_to walk.ends_at + 3.months
    assert_equal [@activity, dinner], SocialPost.current.map(&:activity)
    dinner.cancel by: @anna
    assert_equal [@activity], SocialPost.current.map(&:activity)
    @activity.update! hidden_at: Time.current
    assert_empty SocialPost.current
    @activity.update_columns hidden_at: nil, kind_name: "session"
    assert_empty SocialPost.current
    @activity.update_columns kind_name: "paid"
    travel_to @activity.ends_at
    assert_empty SocialPost.current
  end

  private

  def draft(network, language) = SocialDraft.find_by!(social_post: @post, network:, language:)
  def fresh_check = SocialPost.find(@post.id).photo_check
  def refusals(photo = photos(:poster)) = Activity.find(@activity.id).photo_refusals(photo).map { [it.name, it.reason] }

  def everybody_allows_photos
    PhotoRefusal.delete_all
    Child.update_all photos_allowed: true
  end

  # As far as a photo can say.
  def taken_there(*photos) = photos.each { it.update_columns created_at: @activity.starts_at }

  def refuse(source: "message", **) = PhotoRefusal.create!(source:, **)

  def write_text(language, body, activity: @activity, title: nil)
    now = activity.reload.newest_edition(language)
    assert activity.save_draft(language, seen: now&.mark, by: @anna, title: title || now.title, blocks: [{kind: "text", body:}]).publish(by: @anna)
    activity.reload
  end

  def new_activity(kind_name: "paid", price: 1000)
    Activity.create!(kind_name:, starts_at: 1.month.from_now, ends_at: 1.month.from_now + 2.hours).tap do |activity|
      activity.rates.create! category: "adult", price: price if price
      activity.save_draft("ca", seen: nil, by: @anna, title: "Cap d'Any", blocks: [])
      activity.give_address
      activity.reload
    end
  end
end
