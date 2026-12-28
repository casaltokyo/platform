require "test_helper"
require "support/sample_announcements"

class BlockAnnouncementCardTest < ActiveSupport::TestCase
  include SampleAnnouncements

  setup { @concert, @anna = announcements(:concert), members(:anna) }

  test "without sentences it has those that the announcement begins with" do
    assert_equal ["Cantarem cançons de Nadal. L'entrada és lliure.", "クリスマスの歌を歌います。入場は無料です。", "Hi cantem!"], [card, card("ja"), card(sentences: "Hi cantem!")].map(&:sentences_to_show)
  end

  test "one that cannot be in the mail is not approved, and is left out of one that is" do
    causes = {
      part_off: -> { parts(:community_page).switch_off },
      no_site: -> { parts(:public_site).switch_off },
      missing: -> { @concert.destroy! },
      not_approved: -> { @concert.take_off },
      ended: -> { @concert.update! ends_on: Date.yesterday }
    }
    causes.each do |cause, happen|
      ActiveRecord::Base.transaction do
        block = card
        assert_nil block.refusal
        happen.call
        block = Edition.find(block.edition_id).blocks.last
        cause = :part_off if cause == :no_site
        assert_equal [cause, false], [block.refusal, block.shown?]
        assert_not block.edition.publish(by: @anna), cause
        assert_equal I18n.t(cause, scope: "gestio.blocks.announcement_card.refusals", locale: :ca), block.edition.blocks.last.errors[:announcement_id].sole
        raise ActiveRecord::Rollback
      end
      @concert = Announcement.find(announcements(:concert).id)
    end
    assert card.edition.publish(by: @anna)
  end

  test "to choose there are those that are on the page" do
    with_both
    ends_today = approved(ends_on: Date.current)
    assert_equal [ends_today, @concert], Block::AnnouncementCard.to_choose.to_a
    travel 1.day
    assert_equal [@concert], Block::AnnouncementCard.to_choose.to_a
  end

  test "only an issue holds it" do
    assert_not_includes [*Block::OF_PAGES, *Block::Band.holds, *Block::Columns.holds], "announcement_card"
  end

  private

  def card(language = "ca", **fields)
    issue = NewsletterIssue.create!
    issue.save_draft(language, seen: nil, by: @anna, title: "Butlletí", blocks: [{kind: "text", body: "<p>Hola</p>"}, {kind: "announcement_card", announcement_id: @concert.id, **fields}])
    Edition.find(issue.newest_edition(language).id).blocks.last
  end
end
