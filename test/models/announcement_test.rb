require "test_helper"
require "support/edge_purges"
require "support/sample_announcements"

class AnnouncementTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include EdgePurges
  include SampleAnnouncements

  setup { @anna = members(:anna) }

  test "it is on the page from its approval until the end of its last day" do
    travel_to Time.zone.local(2027, 3, 1, 12)
    announcement = with_both(ends_on: Date.new(2027, 3, 5))
    assert_equal [[announcements(:concert)]] * 2, on_the_pages

    assert announcement.approve(by: @anna, seen: announcement.mark)
    assert_equal [[announcement, announcements(:concert)]] * 2, on_the_pages
    assert_equal [@anna, Time.current], [announcement.approved_by, announcement.approved_at]

    travel_to Time.zone.local(2027, 3, 5, 23, 59, 59)
    assert_equal [[announcement, announcements(:concert)]] * 2, on_the_pages
    travel_to Time.zone.local(2027, 3, 6)
    assert_equal [[announcements(:concert)]] * 2, on_the_pages
  end

  test "it needs a text in both languages, whichever came first, and says what is missing" do
    {"ca" => :no_text_ja, "ja" => :no_text_ca}.each do |language, missing|
      announcement = requested(language:)
      assert_equal [missing], announcement.obstacles
      assert_not announcement.approve(by: @anna, seen: announcement.mark)
      assert_not_predicate announcement.reload, :approved?
      assert_empty announcement.live_editions
    end
  end

  test "a text without a title or without words, and a translation of another version, stop it" do
    announcement = with_both
    assert_empty announcement.obstacles

    write announcement, "ja", ""
    assert_equal [:not_valid_ja], announcement.obstacles
    write announcement, "ja", "ブックフェア", body: ""
    assert_equal [:not_valid_ja], announcement.obstacles
    write announcement, "ja", "ブックフェア"
    write announcement, "ca", "Fira nova"
    assert_equal [:outdated_ja], announcement.obstacles
    assert_not announcement.approve(by: @anna, seen: announcement.mark)
  end

  test "without a last day, or after it, it cannot be approved" do
    announcement = with_both(ends_on: nil)
    assert_equal [:no_last_day], announcement.obstacles
    announcement.update! ends_on: Date.yesterday
    assert_equal [:ended], announcement.obstacles
    announcement.update! ends_on: Date.current
    assert_empty announcement.obstacles

    assert_not approved.update(ends_on: nil)
  end

  test "it is approved only as the member read it" do
    announcement = with_both
    changes = [-> { it.update! link: "https://example.com/another" }, -> { it.update! organization: "Uns altres" }, -> { it.update! ends_on: 2.days.from_now }, -> { write it, "ja", "別のタイトル" }]
    changes.each do |change|
      seen = announcement.mark
      change.call Announcement.find(announcement.id)
      assert_not announcement.approve(by: @anna, seen:)
      assert_empty announcement.obstacles
    end
    assert announcement.approve(by: @anna, seen: announcement.mark)
  end

  test "a button that is pressed twice approves once" do
    announcement = with_both
    seen = announcement.mark
    2.times { assert announcement.approve(by: [@anna, members(:bernat)][it], seen:) }
    assert_equal @anna, announcement.reload.approved_by
  end

  test "taken off the page it keeps its texts, and can be approved again" do
    announcement = approved
    announcement.take_off
    assert_equal [[announcements(:concert)]] * 2, on_the_pages

    assert announcement.approve(by: @anna, seen: announcement.mark)
    assert_equal 2, announcement.editions.count
    assert_includes Announcement.shown_in("ja"), announcement
  end

  test "a link is a whole address of the web, in which nothing hides" do
    {"example.com/fira" => "https://example.com/fira", " http://example.com " => "http://example.com", "HTTPS://Example.com" => "HTTPS://Example.com", "https://example.com/祭り?a=1#b" => "https://example.com/祭り?a=1#b",
     "https://example.com:8080/x@y" => "https://example.com:8080/x@y", "" => nil}.each do |typed, link|
      announcement = Announcement.new(organization: "Llibreters", link: typed)
      assert_predicate announcement, :valid?, typed
      assert_equal [link], [announcement.link]
    end

    ["javascript:alert(1)", "mailto:a@example.com", "/gestio", "//example.com", "https://example.com@evil.example.org", "https://localhost", "https://exаmple.com", "https://\u017Fhop.example.com", "https://example.\u212Ar", "https://example.com/\u202Egpj", "https://example.com/a b", "https://example.com/a\u3000b",
      "https://example.com/\nhttps://example.org", "ftp://example.com", "https://example.com/#{"a" * 500}"].each do |link|
      announcement = Announcement.new(organization: "Llibreters", link:)
      assert_not announcement.valid?, link
      assert_equal [:link], announcement.errors.attribute_names
    end
  end

  test "only what the page shows purges it" do
    announcement = nil
    assert_empty tags_asked { announcement = with_both }
    assert_empty tags_asked { announcement.update! link: nil }

    page = ["an-#{announcement.id.last 12}", "an-list"]
    assert_equal page, tags_asked { announcement.approve by: @anna, seen: announcement.mark }
    assert_equal page, tags_asked { announcement.update! organization: "Uns altres" }
    assert_equal page, tags_asked { write(announcement, "ca", "Fira nova").publish(by: @anna) }
    assert_equal page, tags_asked { announcement.take_off }
    assert_empty tags_asked { announcement.update! organization: "Encara uns altres" }
    on_the_page = approved
    assert_equal ["an-#{on_the_page.id.last 12}", "an-list"], tags_asked { on_the_page.destroy! }
  end

  test "the page is purged when the last day ends, without anybody doing anything" do
    travel_to Time.zone.local(2027, 3, 1, 12)
    announcement = with_both(ends_on: Date.new(2027, 3, 5))
    assert_empty EdgePurge.clock
    announcement.approve by: @anna, seen: announcement.mark
    assert_equal [Time.zone.local(2027, 3, 6)], EdgePurge.clock.pluck(:due_at).uniq

    announcement.update! ends_on: Date.new(2027, 3, 10)
    assert_includes EdgePurge.clock.pluck(:due_at), Time.zone.local(2027, 3, 11)

    travel_to Time.zone.local(2027, 3, 10, 23, 59, 50)
    run_due_jobs
    Fake::CloudflareGateway.sent.clear
    let_pass 9.seconds
    assert_empty purges
    let_pass 20.seconds
    assert_includes purges.flatten, "an-list"
  end

  test "a request goes with its conversation, and what was approved stays" do
    waiting, on_the_page, taken_off = requested, approved, approved.tap(&:take_off)
    [waiting, on_the_page, taken_off].each { it.conversation.destroy! }

    assert_not Announcement.exists?(waiting.id)
    assert_nil on_the_page.reload.conversation_id
    assert_nil taken_off.reload.conversation_id
    assert_includes Announcement.shown_in("ca"), on_the_page
  end

  test "deleting the contact, and joining it with another, leave the announcement in its place" do
    on_the_page = approved
    Contact::Merge.new(Contact.create!(name: "Mercè P."), contacts(:merce)).call
    assert_equal "Mercè P.", on_the_page.conversation.reload.contact.name

    on_the_page.conversation.contact.destroy!
    assert_includes Announcement.shown_in("ca"), on_the_page
  end

  test "declining is to delete it, and what was asked stays in the inbox" do
    announcement = requested
    announcement.destroy!
    assert_predicate announcement.conversation.reload, :waiting?
  end

  test "a copy has everything but the approval, the last day and the conversation" do
    copy = approved.duplicate(by: @anna)
    assert_equal ["Llibreters Inventats", "https://example.com/fira", nil, nil, nil], copy.values_at(:organization, :link, :ends_on, :approved_at, :conversation_id)
    assert_equal %w[ca ja], copy.newest_editions.select(&:draft?).map(&:language)
  end

  private

  def on_the_pages = %w[ca ja].map { Announcement.shown_in(it).to_a }

  def tags_asked
    EdgePurge.delete_all
    yield
    EdgePurge.change.pluck(:tag).sort
  end
end
