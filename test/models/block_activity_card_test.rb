require "test_helper"

class BlockActivityCardTest < ActiveSupport::TestCase
  setup do
    @issue, @activity, @anna = newsletter_issues(:autumn), activities(:chestnuts), members(:anna)
  end

  test "without sentences it has those that the page of the activity begins with, three at the most" do
    assert_equal "Farem castanyes i panellets.", card.sentences_to_show
    assert_equal "栗とパネレッツを作ります。", card("ja").sentences_to_show
    assert_equal "Vine!", card(sentences: " Vine! ").sentences_to_show

    rewrite @activity, "ca", "<h2>Programa</h2><p>Obrim a les 16.30 h. Val 1.500 iens! Vindràs? Porta gana.</p><p>Més.</p>"
    assert_equal "Obrim a les 16.30 h. Val 1.500 iens! Vindràs?", card.sentences_to_show
    rewrite @activity, "ca", "<p>Dissabte<br>a les 16 h.</p>"
    assert_equal "Dissabte a les 16 h.", card.sentences_to_show
    rewrite @activity, "ja", "<p>栗を焼きます。来ますか？楽しみです！最後です。</p>"
    assert_equal "栗を焼きます。来ますか？楽しみです！", card("ja").sentences_to_show
  end

  test "one that cannot be in the mail is not approved, and is left out of one that is" do
    causes = {
      part_off: -> { parts(:activities).switch_off },
      missing: -> { @activity.id = "gone" },
      not_announced: -> { activities(:chestnuts).update_columns announced_at: nil },
      cancelled: -> { activities(:chestnuts).update_columns cancelled_at: 1.day.ago },
      finished: -> { activities(:chestnuts).update_columns starts_at: 2.days.ago, ends_at: 1.day.ago },
      no_text: -> { editions(:chestnuts_ca).update_columns state: "archived" }
    }
    causes.each do |cause, happen|
      ActiveRecord::Base.transaction do
        assert_nil card.refusal
        @activity = activities(:chestnuts).dup.tap { it.id = activities(:chestnuts).id }
        happen.call
        block = card
        assert_equal [cause, false], [block.refusal, block.shown?]
        assert_not block.edition.publish(by: @anna), cause
        assert_equal I18n.t(cause, scope: "gestio.blocks.activity_card.refusals", locale: :ca), block.edition.blocks.last.errors[:activity_id].sole
        raise ActiveRecord::Rollback
      end
      activities(:chestnuts).reload
      @activity = activities(:chestnuts)
    end
  end

  test "sentences that are too long wait in the draft, and are not approved" do
    block = card(sentences: "a" * 601)
    assert_not block.edition.publish(by: @anna)
    assert_equal [:sentences], block.edition.blocks.last.errors.attribute_names

    assert card(sentences: "a" * 600).edition.publish(by: @anna)
  end

  test "to choose there are those that can be in the mail" do
    @activity.update_columns cancelled_at: 1.day.ago
    assert_equal activities(:castells, :dinner), Block::ActivityCard.to_choose.to_a

    activities(:castells, :dinner).each { it.update_columns announced_at: nil }
    assert_empty Block::ActivityCard.to_choose
  end

  test "a hidden one may be unfinished" do
    draft = @issue.save_draft("ca", seen: @issue.newest_edition("ca").mark, by: @anna, title: "Butlletí", blocks: [{kind: "activity_card", sentences: "a" * 601, hidden: true}])
    assert draft.publish(by: @anna)
  end

  test "only an issue holds it" do
    assert_raises(ArgumentError) { posts(:calcotada).save_draft("ca", seen: posts(:calcotada).newest_edition("ca").mark, by: @anna, title: "x", blocks: [{kind: "activity_card"}]) }
    assert_not_includes [*Block::Band.holds, *Block::Columns.holds], "activity_card"
    assert_raises(ArgumentError) { @issue.save_draft("ca", seen: @issue.newest_edition("ca").mark, by: @anna, title: "x", blocks: [{kind: "band"}]) }
  end

  private

  def card(language = "ca", **fields)
    issue = NewsletterIssue.create!
    issue.save_draft(language, seen: nil, by: @anna, title: "Butlletí", blocks: [{kind: "text", body: "<p>Hola</p>"}, {kind: "activity_card", activity_id: @activity.id, **fields}])
    Edition.find(issue.newest_edition(language).id).blocks.last
  end

  def rewrite(record, language, body)
    record.reload.save_draft(language, seen: record.newest_edition(language).mark, by: @anna, title: "Castanyada", blocks: [{kind: "text", body:}]).publish(by: @anna)
  end
end
