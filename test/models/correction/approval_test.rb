require "test_helper"
require "support/sample_corrections"

class Correction::ApprovalTest < ActiveSupport::TestCase
  include SampleCorrections

  test "a list of three publishes three texts, and leaves a refused fourth as it was" do
    bring posts: %w[a b c d].map { old_post(it, it.upcase, paragraph("Aquest any fem un dinà.")) }
    corrections = %w[a b c d].map { found(of(it), finding("dinà", "dinar")).sole }
    corrections.last.then { it.refuse seen: it.mark, by: members(:bernat) }
    before = live("d").mark
    approval = approve_all

    assert_equal [3, 0, []], [approval.editions.size, approval.left_out, approval.refused]
    assert_equal ["<p>Aquest any fem un dinar.</p>"] * 3, %w[a b c].map { body live(it) }
    assert_equal [before, "<p>Aquest any fem un dinà.</p>"], [live("d").mark, body(live("d"))]
    assert_equal ["approved"] * 3 + ["refused"], corrections.map { it.reload.state }
    assert_equal members(:anna), corrections.first.decided_by
    assert_equal members(:anna), live("a").published_by
    assert_empty Post.where(id: %w[a b c d].map { of(it).id }).filter_map { it.draft_edition("ca") }
  end

  test "several in one text all find their place, also when one brings the words of another" do
    bring posts: [old_post("a", "Sopà de maig", paragraph("El 5 de maig, i el 6 de juny."))]
    found of("a"), finding("Sopà", "Sopar", text: "title"), finding("5 de maig", "6 de juny o 5 de maig", kind: "date"), finding("6 de juny", "7", kind: "date"), finding("El", "Serà el")
    approve_all

    assert_equal ["Sopar de maig", "<p>Serà el 6 de juny o 5 de maig, i el 7.</p>"], [live("a").title, body(live("a"))]
  end

  test "the blocks that are not words stay" do
    page = pages(:about)
    brought page, as: "about", language: "ca", text_digest: "x"
    was = page.live_edition("ca").tap(&:load_texts).blocks.map(&:content)
    found page, finding("El castell", "El castell de prova", text: "video_3_caption")
    approve_all
    now = page.reload.live_edition("ca").tap(&:load_texts).blocks.map(&:content)

    assert_equal was.size, now.size
    assert_equal [3], was.each_index.reject { was[it] == now[it] }
    assert_equal "El castell de prova", now[3][3][:caption]
  end

  test "a text edited since it was read is left out, and is shown again" do
    bring posts: %w[a b].map { old_post(it, it.upcase, paragraph("Un dinà")) }
    corrections = %w[a b].map { found(of(it), finding("dinà", "dinar")).sole }
    write_here(of("a"), "Editat", body: "<p>Un dinà i un sopar</p>").publish(by: members(:bernat))
    approval = Correction::Approval.new(corrections: corrections.map(&:mark), texts: [], by: members(:anna)).run

    assert_equal [1, 1], [approval.editions.size, approval.left_out]
    assert_equal ["Editat", "<p>Un dinà i un sopar</p>"], [live("a").title, body(live("a"))]
    assert_equal corrections.first, Correction::List.new.left_out.sole.corrections.sole
    assert_equal [live("a")], TextReading.unread
  end

  test "a draft that a member has open stays as it is, and so does the text under it" do
    bring posts: [old_post("a", "A", paragraph("Un dinà"))]
    one = found(of("a"), finding("dinà", "dinar")).sole
    draft = write_here(of("a"), "A mig escriure")
    before = [draft.mark, live("a").mark]
    approval = Correction::Approval.new(corrections: [one.mark], texts: [draft.mark], by: members(:anna)).run

    assert_equal [0, 2], [approval.editions.size, approval.left_out]
    assert_equal before, [of("a").draft_edition("ca").mark, live("a").mark]
    assert_equal [one], Correction::List.new.left_out.sole.corrections
    assert_empty TextReading.unread

    of("a").discard_draft "ca", seen: draft.mark
    assert_equal [one], Correction::List.new.groups.sole.corrections
  end

  test "what was found in a draft that a member is writing waits until it is published" do
    bring posts: [old_post("a", "A")]
    draft = write_here(of("a"), "A nova", body: "<p>Un dinà</p>")
    one = found(of("a"), finding("dinà", "dinar")).sole
    list = Correction::List.new
    assert_equal [[], [], [one]], [list.groups, list.new_texts, list.left_out.sole.corrections]

    draft.publish by: members(:bernat)
    assert_equal [one], Correction::List.new.groups.sole.corrections
  end

  test "what was not on the screen stays in the list, and is about the new text" do
    bring posts: [old_post("a", "A", paragraph("Un dinà i un sopà"))]
    seen, other = found(of("a"), finding("dinà", "dinar"), finding("sopà", "sopar"))
    Correction::Approval.new(corrections: [seen.mark], texts: [], by: members(:anna)).run

    assert_equal "<p>Un dinar i un sopà</p>", body(live("a"))
    assert_equal [other], Correction::List.new.groups.sole.corrections
    approve_all
    assert_equal "<p>Un dinar i un sopar</p>", body(live("a"))
  end

  test "one that was changed after the page was opened is not published" do
    bring posts: [old_post("a", "A", paragraph("Un dinà"))]
    one = found(of("a"), finding("dinà", "dinar")).sole
    seen = one.mark
    one.reword seen:, new_words: "àpat"
    approval = Correction::Approval.new(corrections: [seen], texts: [], by: members(:anna)).run

    assert_equal [0, 1], [approval.editions.size, approval.left_out]
    assert_equal "<p>Un dinà</p>", body(live("a"))
  end

  test "one that was refused can come back after the others were published" do
    bring posts: [old_post("a", "A", paragraph("Un dinà i un sopà"))]
    one, other = found(of("a"), finding("dinà", "dinar"), finding("sopà", "sopar"))
    other.refuse seen: other.mark, by: members(:anna)
    approve_all
    other = Correction.find(other.id)
    assert other.take_back(seen: other.mark)
    approve_all

    assert_equal "<p>Un dinar i un sopar</p>", body(live("a"))
    assert_predicate one.reload, :approved?
  end

  test "a text that cannot be published stays in the list, and the others go out" do
    bring posts: %w[a b].map { old_post(it, it.upcase, paragraph("Un dinà")) }
    import posts: [old_post("a", "A nova", paragraph("Un dinà nou")), old_post("b", "B", paragraph("Un dinà"))]
    draft = of("a").draft_edition("ca")
    draft.blocks.create!(type: "Block::Button", position: 1, label: "Sense enllaç")
    %w[a b].each { found of(it), finding("dinà", "dinar") }
    approval = approve_all

    assert_equal [[live("b")], [of("a")], 2], [approval.editions, approval.refused, approval.left_out]
    assert_equal "<p>Un dinà nou</p>", body(of("a").draft_edition("ca"))
    assert_equal [of("a")], Correction::List.new.groups.map(&:owner)
  end

  test "what the last import brings is in a second list, and what was approved is not" do
    first = old_post("a", "A", paragraph("Un dinà"))
    bring posts: [first]
    found of("a"), finding("dinà", "dinar")
    approve_all
    assert_empty TextReading.unread

    import posts: [first, old_post("b", "B", paragraph("Un sopà")), old_post("c", "C", paragraph("Tot bé"))]
    assert_equal [of("b"), of("c")], TextReading.unread.map(&:owner)
    assert_predicate Correction::List.new, :empty?

    found of("b"), finding("sopà", "sopar")
    found of("c")
    list = Correction::List.new
    assert_equal [[of("b")], [of("b"), of("c")]], [list.groups.map(&:owner), list.new_texts.map(&:owner)]
    assert_nil live("c")
    assert_equal 0, approve_all.left_out
    assert_equal ["<p>Un sopar</p>", "<p>Tot bé</p>"], [body(live("b")), body(live("c"))]
    assert_predicate Correction::List.new, :empty?
    assert_empty TextReading.unread
  end

  test "a new text goes out only when the member saw that it does, and once somebody has read it" do
    bring posts: [old_post("a", "A")]
    import posts: [old_post("a", "A"), old_post("b", "B", paragraph("Un sopà"))]
    assert_empty Correction::List.new.new_texts

    one = found(of("b"), finding("sopà", "sopar")).sole
    approval = Correction::Approval.new(corrections: [one.mark], texts: [], by: members(:anna)).run
    assert_equal 1, approval.left_out
    assert_nil live("b")
  end

  test "a new text stays while one of its corrections was not on the screen, or when it is another by now" do
    bring posts: [old_post("a", "A")]
    import posts: [old_post("a", "A"), old_post("b", "B", paragraph("Un dinà i un sopà"))]
    one, = found(of("b"), finding("dinà", "dinar"), finding("sopà", "sopar"))
    seen = Correction::List.new.new_texts.map(&:mark)
    approval = Correction::Approval.new(corrections: [one.mark], texts: seen, by: members(:anna)).run
    assert_equal [2, nil], [approval.left_out, live("b")]

    import posts: [old_post("a", "A"), old_post("b", "B", paragraph("Un altre text"))]
    approval = Correction::Approval.new(corrections: [], texts: seen, by: members(:anna)).run
    assert_equal [1, nil], [approval.left_out, live("b")]
  end

  test "one whose words are there twice after the others were published is shown apart" do
    bring posts: [old_post("a", "A", paragraph("Un dinà i un sopà"))]
    seen, other = found(of("a"), finding("dinà", "sopà nou"), finding("sopà", "sopar"))
    Correction::Approval.new(corrections: [seen.mark], texts: [], by: members(:anna)).run

    assert_equal [[], [other]], Correction::List.new.then { [it.groups, it.left_out.sole.corrections] }
  end

  test "a translation that was read next to its text is still up to date, and one that was behind is not" do
    bring posts: [old_post("a", "Un dinà", translationId: "a"), old_post("b", "例の昼食", language: "ja", translationId: "a")]
    found of("a"), finding("dinà", "dinar", text: "title")
    assert_not of("a").newest_edition("ja").outdated?
    approve_all
    assert_equal "Un dinar", live("a").title
    assert_not of("a").newest_edition("ja").outdated?

    write_here(of("a"), "Un dinar més").publish(by: nil)
    found of("a"), finding("més", "nou", text: "title")
    approve_all
    assert of("a").newest_edition("ja").outdated?
  end

  test "a translation that nobody read with it is behind" do
    bring posts: [old_post("a", "Un dinà", translationId: "a"), old_post("b", "例の昼食", language: "ja", translationId: "a")]
    record = findings_for(of("a"), finding("dinà", "dinar", text: "title"))
    record["read"].delete "ja"
    assert_empty load_file(record).problems
    approve_all

    assert of("a").newest_edition("ja").outdated?
  end

  # As in the old site, where a page was copied for the next activity and its translation was not.
  test "five activities with the name or the place of another in Japanese are corrected from their record" do
    activities = 5.times.map { |number| old_event("sortida-#{number}", "Sortida #{number}", paragraph("Ens trobem a la Sala #{number}.")) }
    bring events: activities
    five = 5.times.map do |number|
      of("sortida-#{number}").tap { write_here(it, (number < 3) ? "例の遠足#{number}" : "古い遠足", language: "ja", body: "<p>会場は#{(number < 3) ? "古い会館" : "ホール#{number}"}です。</p>").publish(by: nil) }
    end
    five.each.with_index do |activity, number|
      found activity.reload, (number < 3) ?
        finding("古い会館", "ホール#{number}", language: "ja", kind: "place", old_meaning: "the Old Hall", new_meaning: "Room #{number}") :
        finding("古い遠足", "例の遠足#{number}", language: "ja", text: "title", kind: "name", old_meaning: "Old outing", new_meaning: "Outing #{number}")
    end
    list = Correction::List.new
    assert_equal 5.times.map { "Sortida #{it}" }, list.groups.map(&:title)
    assert list.groups.all?(&:facts?)
    approve_all

    assert_equal 5.times.map { ["例の遠足#{it}", "<p>会場はホール#{it}です。</p>"] }, 5.times.map { |number| live("sortida-#{number}", "ja").then { [it.title, body(it)] } }
  end
end
