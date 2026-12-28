require "test_helper"
require "support/sample_lesson_packs"

class GrantReport::MemorandumTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper
  include SampleLessonPacks

  test "an activity that was held gives its report, and one that was cancelled says that it was not held" do
    assert_equal [true, recaps(:walk)], activities(:walk).memorandum.then { [it.held, it.recap] }
    assert_nil activities(:chestnuts).memorandum.held
    activities(:walk).update_columns cancelled_at: Time.current
    assert_equal false, activities(:walk).memorandum.held
  end

  test "what the Casal said in Catalan is the page, what was posted and what the guests were told" do
    activity = activities(:chestnuts)
    social_drafts(:chestnuts_x_ca).mark_posted(photo_id: nil, by: members(:anna), text: "Vine a la castanyada!")
    social_posts(:chestnuts).drafts.find { it.language == "ja" }.mark_posted(photo_id: nil, by: members(:anna), text: "見本")
    GuestNotice.create!(activity:, kind: "message", body_ca: "Porteu el davantal.", body_ja: "見本").update_columns sent_at: Time.current
    GuestNotice.create!(activity:, kind: "message", body_ca: "Encara no enviat.", body_ja: "見本")
    GuestNotice.create!(activity:, kind: "message", body_ja: "見本").update_columns sent_at: Time.current
    page, *others = activity.memorandum.messages

    assert_equal ["page", activity.page_url("ca")], [page.kind, page.address]
    assert_includes page.text, activity.live_edition("ca").name
    assert_equal [["x", "Vine a la castanyada!"], ["notice", "Porteu el davantal."]], others.map { [it.kind, it.text] }
  end

  test "an activity without a text in Catalan, or that the public never saw, has no page to show" do
    assert_empty activities(:board_meeting).memorandum.messages
    assert_empty activities(:secret).memorandum.messages
  end

  test "the adult classes count their pupils and lessons, and the rest is for a person to write" do
    LegalText.write_missing
    travel_to Time.zone.local(2026, 12, 1, 12)
    with_given 2
    memorandum = activities(:adult_classes).memorandum

    assert_equal({pupils: 1, lessons: 2, teachers: [contacts(:roger).label]}, memorandum.classes)
    assert_equal %i[hours partner], memorandum.by_hand
    assert_equal [true, nil], activities(:running).memorandum.then { [it.held, it.classes] }
  end
end
