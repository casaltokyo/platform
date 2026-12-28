require "test_helper"
require "support/family_deleting"
require "support/patufets"
require "support/sent_photos"

class FamilyDeletionTest < ActionDispatch::IntegrationTest
  include FamilyDeleting
  include Patufets
  include SentPhotos

  setup do
    two_weeks_before_the_session
    @merce = identities(:merce)
  end

  test "a browser that stayed signed in asks for a code first, which leads back to the page" do
    sign_in @merce, created_at: 16.minutes.ago
    get family_deletion_path
    assert_select "form input[type=checkbox]", 0
    form = css_select("main form").sole
    perform_enqueued_jobs { post form["action"], params: form.css("input[name]").to_h { [it["name"], it["value"]] } }
    patch access_code_path, params: {code: Fake::PostmarkGateway.sent.last[:mail].subject[/\d{6}/], passkeys: "1"}

    assert_redirected_to family_deletion_path
    follow_redirect!
    assert_select "input[name='children[]']", 3
  end

  test "whoever opened the page in time has a quarter of an hour to read it, and nobody else can send it" do
    sign_in @merce, created_at: 14.minutes.ago
    open_deletion
    travel 16.minutes
    assert_no_difference(-> { Child.count }) { send_deletion account: "1" }
    assert_redirected_to family_deletion_path

    sign_in @merce, created_at: 16.minutes.ago
    assert_no_difference(-> { Child.count }) { send_deletion account: "1" }
    @page_token = nil
    assert_no_difference(-> { Child.count }) { send_deletion account: "1" }

    sign_in identities(:jordi), created_at: 1.minute.ago
    open_deletion
    sign_in @merce, created_at: 1.minute.ago
    assert_no_difference(-> { Child.count }) { send_deletion account: "1" }

    sign_in @merce, created_at: 14.minutes.ago
    open_deletion
    travel 14.minutes
    send_deletion account: "1"
    assert_redirected_to sign_in_path
    assert_equal I18n.t("open.family_deletions.create.all_gone", locale: :ca), flash[:notice]
  end

  test "before the button it says what is cancelled, what money comes back, what is open and what stays, in both languages" do
    booking = session_confirmed(@pau)
    assert booking.money_came(way: "cash", received_at: Time.current, seen: booking.total, by: members(:anna))
    sign_in @merce
    get family_deletion_path
    assert_select "#coming li", /Et tornarem 1\.500 ¥/
    assert_select "#unfinished li", /T'enviarem|t'enviarem/
    assert_select "#stays li", 3
    assert_operator response.body.index('id="stays"'), :<, response.body.index("<button class=\"button w-full\"")

    travel_to Time.zone.local(2027, 1, 20, 12)
    sign_in @merce
    get "/ja/compte/familia/baixa"
    assert_select "html[lang=ja]"
    assert_select "#coming li", /1,500円は返金されません/
    assert_select "#coming a[href*='/ja/la-meva-inscripcio']", 1
    assert_select "main", text: /translation missing/i, count: 0
  end

  test "it says when a member has to decide about the money, and when a transfer can still come" do
    moved, unseen = session_confirmed(@pau), session_confirmed(@laia)
    assert moved.money_came(way: "cash", received_at: Time.current, seen: moved.total, by: members(:anna))
    unseen.update_columns way_to_pay: "transfer"
    @session.update_columns moved_at: 1.minute.from_now
    travel_to Time.zone.local(2027, 1, 20, 12)

    {"" => [/mirarà si et tornem els 1\.500 ¥/, /esperarem 90 dies/], "/ja" => [/1,500円の返金については/, /90日間/]}.each do |language, (money, transfer)|
      sign_in @merce
      get "#{language}/compte/familia/baixa"
      assert_select "#coming li", money
      assert_select "#unfinished li", transfer
    end
  end

  test "the photos that it ticks go at once from the galleries where it was, and no other" do
    gallery = in_gallery_of_family
    other = photos(:hill).tap { it.update! picture: upload(draw(80, 40)) }
    sign_in @merce
    get family_deletion_path
    assert_equal [gallery.id], css_select("input[name='photos[]']").pluck("value")

    delete_family photos: [gallery.id, other.id]
    assert Child.exists?(@pau.id), "the other parent keeps those that were not ticked"
    assert_equal [false, true], [gallery, other].map { Photo.exists?(it.id) }
    assert_nil PhotoRemoval.where.not(id: photo_removals(:path)).sole.removed_by
    sign_in members(:anna)
    get gestio_photo_removals_path
    assert_select "main", /una família, en donar-se de baixa/
  end

  test "photos alone, or too many of them, are for the board" do
    gallery = in_gallery_of_family
    sign_in @merce
    open_deletion
    send_deletion photos: [gallery.id]
    assert_equal I18n.t("open.family_deletions.create.nothing_chosen", locale: :ca), flash[:alert]
    delete_family photos: [gallery.id, *Array.new(Family::Deletion::MOST_PHOTOS) { "x#{it}" }]
    assert_match(/fins a 10 fotos/, flash[:alert])
    assert Photo.exists?(gallery.id)
    assert Child.exists?(@pau.id)
  end

  test "photos go only with the account, and once" do
    gallery = in_gallery_of_family
    sign_in @merce
    open_deletion
    send_deletion children: [@pau.id], photos: [gallery.id]
    assert_equal [false, true], [Child.exists?(@pau.id), Photo.exists?(gallery.id)]

    contacts(:merce).update! asked_to_leave_at: Time.current
    delete_family photos: [gallery.id]
    assert Photo.exists?(gallery.id)
  end

  test "one child goes and the parent stays signed in, and nobody deletes the child of another family" do
    stranger = Family.create!.children.create!(name: "Ona Inventada", birth_date: "2020-01-01")
    sign_in @merce
    open_deletion
    send_deletion children: [@pau.id, stranger.id]
    assert_redirected_to family_path
    assert_equal [false, true, true], [@pau, @laia, stranger].map { Child.exists?(it.id) }
    get family_path
    assert_response :success
  end

  test "a contact that asked and waits says so to the board" do
    session_confirmed(@pau)
    sign_in @merce
    delete_family
    assert_equal I18n.t("open.family_deletions.create.soon_gone", locale: :ca), flash[:notice]
    get account_path
    assert_redirected_to sign_in_path

    sign_in members(:anna)
    get gestio_contact_path(contacts(:merce))
    assert_select "#asked-to-leave", /10 de gener/
  end

  test "somebody who only has an address can delete it" do
    sign_in identities(:carla)
    get family_deletion_path
    assert_response :success
    delete_family
    assert_not Identity.exists?(identities(:carla).id)
  end

  private

  def delete_family(**)
    open_deletion
    send_deletion account: "1", **
  end

  # A photo that visitors see, of an activity where the family was.
  def in_gallery_of_family
    walk = activities(:walk)
    Booking.new(activity: walk, contact: contacts(:merce), name: "Mercè Prova", email_address: "merce@example.com", language: "ca", state: "confirmed", confirmed_at: walk.starts_at - 1.day).save!(validate: false)
    with_original(photos(:path))
  end
end
