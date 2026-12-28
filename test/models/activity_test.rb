require "test_helper"

class ActivityTest < ActiveSupport::TestCase
  setup do
    # The dates of an activity have no seconds.
    travel_to Time.current.beginning_of_minute
    @activity = activities(:chestnuts)
    @anna = members(:anna)
  end

  test "each kind decides on its page, its sign-up, its price and who is told" do
    decided = Activity::Kind::ALL.transform_values { [it.page?, it.sign_up, it.payment?, it.newsletter, it.social_drafts, it.calendar, it.dated?] }

    assert_equal({
      "paid" => [true, :always, true, :everybody, true, :public, true],
      "free" => [true, :if_wanted, false, :everybody, true, :public, true],
      "session" => [true, :always, true, :own_list, false, :public, true],
      "course" => [true, :always, true, :own_list, false, :public, true],
      "internal" => [false, :never, false, :nobody, false, :board, true],
      "standing" => [false, :never, false, :nobody, false, :nobody, false]
    }, decided)
  end

  test "an activity goes from tentative to recap, one step at a time" do
    activity = new_activity
    assert_equal ["tentative", %w[save_the_date details], false], [activity.phase, activity.next_phases, activity.visible?]

    assert activity.enter("save_the_date", by: @anna)
    assert_equal [%w[details], true], [activity.next_phases, activity.reload.visible?]
    assert activity.enter("details", by: @anna)
    assert_empty activity.next_phases
    travel_to activity.ends_at
    assert_equal %w[recap], activity.next_phases
    assert activity.enter("recap", by: @anna)
    assert_empty activity.reload.next_phases
    assert_predicate activity, :visible?
  end

  test "a phase that is not the next one is refused, and the same click twice is not" do
    assert_not @activity.enter("save_the_date", by: @anna)
    assert_not @activity.enter("recap", by: @anna)
    assert_equal ["No s'ha fet: l'activitat ja és en una altra fase. Mira com està ara."], @activity.errors[:phase].uniq
    assert @activity.enter("details", by: @anna)
    assert_equal "details", @activity.reload.phase
  end

  test "a phase publishes the first text, and leaves the translation as a draft" do
    activity = new_activity
    activity.save_draft("ja", seen: nil, by: @anna, title: "新年会", blocks: [])
    assert activity.enter("save_the_date", by: @anna)

    activity.reload
    assert_equal "Cap d'Any", activity.live_edition("ca").title
    assert_equal @anna, activity.live_edition("ca").published_by
    assert_nil activity.live_edition("ja")
    assert activity.draft_edition("ja")
  end

  test "a phase publishes the Japanese text that was written first, and not its Catalan translation" do
    activity = new_activity(title: "忘年会", language: "ja")
    activity.save_draft("ca", seen: nil, by: @anna, title: "Sopar de cap d'any", blocks: [])
    assert_equal "ja", activity.reload.language_written
    assert activity.enter("save_the_date", by: @anna)

    activity.reload
    assert_equal "忘年会", activity.live_edition("ja").title
    assert_nil activity.live_edition("ca")
    assert activity.draft_edition("ca")
  end

  test "a phase does not publish a translation whose original draft was given up, nor the copy of one" do
    activity = new_activity
    activity.save_draft("ja", seen: nil, by: @anna, title: "焼き栗", blocks: [])
    activity.discard_draft "ca", seen: activity.newest_edition("ca").mark

    [activity.reload, activity.duplicate(by: @anna, starts_at: 1.year.from_now)].each do |alone|
      assert_not alone.enter("save_the_date", by: @anna)
      assert_equal %i[only_translation], alone.errors.details[:phase].pluck(:error)
    end
  end

  test "a translation that was published after its original draft was given up is the first text from then on" do
    activity = new_activity
    activity.save_draft("ja", seen: nil, by: @anna, title: "焼き栗", blocks: [])
    activity.discard_draft "ca", seen: activity.newest_edition("ca").mark
    activity.draft_edition("ja").publish by: @anna
    activity.reload.save_draft "ca", seen: nil, by: @anna, title: "Castanyes", blocks: []

    assert activity.reload.enter("save_the_date", by: @anna)
    assert activity.reload.draft_edition("ca")
  end

  test "what has a recap does not get a date in the future, and one in the past can be corrected" do
    activity = Activity.recap.sole
    assert_not activity.update(starts_at: 1.day.from_now, ends_at: 2.days.from_now)
    assert_equal %i[ends_at], activity.errors.attribute_names
    assert activity.reload.update(starts_at: 2.days.ago, ends_at: 1.day.ago)
  end

  test "a phase does not publish a translation that is left alone, and goes on once somebody has published it" do
    activity = activities(:chestnuts)
    activity.update! starts_at: 2.days.ago, ends_at: 1.day.ago, sign_up_closes_at: 3.days.ago
    activity.save_draft("ja", seen: activity.newest_edition("ja").mark, by: @anna, title: "焼き栗", blocks: [])
    activity.withdraw "ca", seen: activity.live_edition("ca").mark
    assert_not activity.enter("recap", by: @anna)
    assert_equal %i[only_translation], activity.errors.details[:phase].pluck(:error)
    assert activity.draft_edition("ja")

    activity.draft_edition("ja").publish by: @anna
    assert activity.reload.enter("recap", by: @anna)
  end

  test "a phase with an unfinished text, or a paid activity without a price, changes nothing" do
    activity = new_activity(title: "", price: nil)
    assert_not activity.enter("save_the_date", by: @anna)
    assert_equal %i[text_unfinished], activity.errors.details[:phase].pluck(:error)
    assert_equal ["tentative", nil], activity.reload.values_at(:phase, :announced_at)

    activity = new_activity(price: nil)
    assert_not activity.enter("details", by: @anna)
    assert_equal %i[no_price], activity.errors.details[:phase].pluck(:error)
    assert_empty activity.reload.live_editions
  end

  test "an activity that was announced and is cancelled keeps its page, and one that was not stays unknown" do
    [[@activity, true], [activities(:secret), false]].each do |activity, visible|
      assert activity.cancel(by: @anna)
      assert_equal [true, visible, @anna, []], [activity.cancelled?, activity.reload.visible?, activity.cancelled_by, activity.next_phases]
      assert_not activity.cancel(by: @anna)
    end

    @activity.take_up_again
    assert_equal ["details", false], [@activity.phase, @activity.cancelled?]
    assert_not activities(:walk).cancel(by: @anna)
  end

  test "the sign-up opens and closes by itself" do
    thursday = Time.zone.local(2027, 6, 10, 23, 59)
    @activity.update! starts_at: thursday + 3.days, ends_at: thursday + 3.days + 2.hours, sign_up_opens_at: thursday - 7.days, sign_up_closes_at: thursday

    {thursday - 8.days => :upcoming, thursday - 7.days => :open, thursday - 1.minute => :open, thursday + 1.minute => :closed, thursday + 3.days => :closed, thursday + 4.days => nil}.each do |time, state|
      travel_to time
      assert_equal [state], [@activity.sign_up_state], time.to_s
    end
  end

  test "the sign-up without a closing date closes when the activity begins" do
    @activity.update! sign_up_closes_at: nil

    travel_to @activity.starts_at - 1.minute
    assert_equal :open, @activity.sign_up_state
    travel_to @activity.starts_at
    assert_equal :closed, @activity.sign_up_state
  end

  test "the sign-up is not open before the details are published, nor asked for where it is not wanted" do
    dinner = activities(:dinner)
    dinner.update! sign_up_opens_at: 1.day.ago
    assert_equal :not_announced, dinner.sign_up_state
    dinner.update! sign_up_opens_at: 1.day.from_now
    assert_equal :upcoming, dinner.sign_up_state
    dinner.update! needs_sign_up: false
    assert_equal :not_needed, dinner.sign_up_state
    @activity.update! needs_sign_up: false
    assert_equal :open, @activity.sign_up_state
  end

  test "an internal activity has no public address, whatever it was before" do
    meeting = new_activity(kind_name: "internal", price: nil)
    assert_nil meeting.path
    assert_not_predicate meeting, :visible?
    assert_empty meeting.next_phases

    secret = activities(:secret)
    secret.rates.destroy_all
    secret.reload.update! kind_name: "internal"
    assert_nil Address.find_by(path: "/activitats/sorpresa-2126")
    assert_nil secret.path
    secret.update! kind_name: "free"
    assert_equal "/activitats/una-sorpresa-2126", secret.reload.path
  end

  test "an activity that visitors know cannot become internal" do
    dinner = activities(:dinner)

    assert_not dinner.update(kind_name: "internal")
    assert_equal %i[already_announced], dinner.errors.details[:kind_name].pluck(:error)
    assert dinner.update(kind_name: "session")
  end

  test "the address has the year, once" do
    assert_equal "/activitats/cap-d-any-#{1.month.from_now.year}", new_activity.path
    assert_equal "/activitats/sopar-2031", new_activity(title: "Sopar 2031").path
    assert_equal "/activitats/activitat-#{1.month.from_now.year}", new_activity(title: "忘年会", language: "ja").path
  end

  test "dates in the wrong order are refused, and so is a price of what is free" do
    assert_not @activity.update(ends_at: @activity.starts_at)
    assert_not @activity.update(ends_at: 1.day.after(@activity.starts_at), sign_up_closes_at: 2.days.after(@activity.starts_at))
    assert_not @activity.update(sign_up_closes_at: @activity.sign_up_opens_at)
    assert_not Activity.new(kind_name: "free").valid?
    assert_not @activity.reload.update(kind_name: "free")
    assert_equal %i[of_free], @activity.errors.details[:rates].pluck(:error)
  end

  test "the next activities come nearest first, and leave the list when they finish" do
    assert_equal activities(:chestnuts, :castells, :dinner), Activity.shown_in("ca").upcoming.to_a
    assert_equal activities(:chestnuts, :castells), Activity.shown_in("ja").upcoming.to_a

    travel_to @activity.ends_at
    assert_equal activities(:castells, :dinner), Activity.shown_in("ca").upcoming.to_a
    assert_equal @activity, Activity.shown_in("ca").past.first
  end

  test "the last price of a page that shows prices cannot be taken away" do
    @activity.rates.where.not(id: rates(:chestnuts_adult).id).destroy_all
    assert_not @activity.reload.update(rates_attributes: {"0" => {"id" => rates(:chestnuts_adult).id, "category" => "adult", "price" => ""}})
    assert_equal %i[no_price], @activity.errors.details[:rates].pluck(:error)
    assert activities(:dinner).update(kind_name: "paid")
    assert_not activities(:walk_3).update(kind_name: "paid")
  end

  test "a sign-up without a last day opens before the activity begins" do
    @activity.assign_attributes sign_up_opens_at: @activity.starts_at, sign_up_closes_at: nil
    assert_not_predicate @activity, :valid?
    assert_includes @activity.errors[:sign_up_opens_at].first, "abans que comenci"
    @activity.sign_up_opens_at -= 1.minute
    assert_predicate @activity, :valid?
    @activity.assign_attributes sign_up_opens_at: @activity.starts_at, sign_up_closes_at: @activity.ends_at
    assert_predicate @activity, :valid?
  end

  test "what the form left empty goes away, and the rest is kept" do
    adult, minor, apron = rates(:chestnuts_adult, :chestnuts_minor, :chestnuts_apron)
    @activity.update! rates_attributes: {
      "0" => {"id" => adult.id, "category" => "adult", "price" => "3500"}, "1" => {"id" => minor.id, "category" => "minor", "price" => ""},
      "2" => {"id" => apron.id, "category" => "product", "name_ca" => "", "name_ja" => "", "price" => "", "stock" => ""},
      "3" => {"category" => "product", "name_ca" => "Tassa", "name_ja" => "カップ", "price" => "800", "stock" => ""}, "4" => {"category" => "product", "name_ca" => "", "name_ja" => "", "price" => ""}
    }

    assert_equal [["adult", nil, 3500], ["infant", nil, 0], ["product", "Tassa", 800]], @activity.reload.rates.map { [it.category, it.name_ca, it.price] }
    assert_not @activity.update(rates_attributes: {"0" => {"category" => "product", "name_ca" => "Tassa", "name_ja" => "", "price" => "1"}})
  end

  test "a change of a price or of the venue purges the page" do
    {rates(:chestnuts_adult) => {price: 1}, venues(:hall) => {address: "東京都見本区例町9"}}.each do |record, change|
      EdgePurge.delete_all
      record.update! change
      assert_operator EdgePurge.pluck(:tag).to_set, :superset?, record.edge_tags.to_set
    end
    assert_equal @activity.edge_tags, rates(:chestnuts_adult).edge_tags
  end

  private

  def new_activity(title: "Cap d'Any", language: "ca", kind_name: "paid", price: 1000)
    Activity.create!(kind_name:, starts_at: 1.month.from_now, ends_at: 1.month.from_now + 2.hours).tap do |activity|
      activity.rates.create! category: "adult", price: price if price
      activity.save_draft(language, seen: nil, by: @anna, title:, blocks: [])
      activity.give_address
      activity.reload
    end
  end
end
