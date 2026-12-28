require "test_helper"

class TermTest < ActiveSupport::TestCase
  test "the newest term comes first, and the seasons follow the year" do
    Term.create! season: "winter", year: 2127
    Term.create! season: "spring", year: 2126
    assert_equal ["Hivern 2127", "Tardor 2126", "Primavera 2126"], Term.newest_first.map(&:name)
    assert_equal "2126年秋", terms(:autumn_2126).name(:ja)
  end

  test "the programme has the last four terms with a session that visitors can see in that language" do
    assert_equal [terms(:autumn_2126)], Term.on_programme("ja")
    editions(:castells_ja).update_columns state: "draft"
    assert_equal [[terms(:autumn_2126)], []], %w[ca ja].map { Term.on_programme(it).to_a }

    later = (2127..2130).map { |year| Term.create!(season: "spring", year:).tap { |term| copy_session(term) } }
    assert_equal later.reverse, Term.on_programme("ca")
    later.last.sessions.sole.update! hidden_at: Time.current
    assert_equal [*later[0..2].reverse, terms(:autumn_2126)], Term.on_programme("ca")
  end

  test "only a session can be in a term, and leaves it when it becomes something else" do
    activities(:castells).update! kind_name: "course"
    assert_nil activities(:castells).reload.term
    activities(:walk).update! term: terms(:autumn_2126)
    assert_nil activities(:walk).reload.term
  end

  test "a term with sessions is not deleted" do
    assert_not terms(:autumn_2126).destroy
    activities(:castells).update! term: nil
    assert terms(:autumn_2126).reload.destroy
  end

  test "a new session takes what the last one had, except its price and its texts" do
    activities(:castells).update! places: 12, most_infants: 6
    added = Term::NewSession.new(term: terms(:autumn_2126), title: "L'escola", starts_at: "2126-12-15T10:00", ends_at: "2126-12-15T12:00", price: "1800")
    assert added.save(by: members(:anna)), added.errors.full_messages.to_s

    session = added.activity.reload
    assert_equal [12, 6, venues(:hall), %w[allergies children photos], %w[cash], "tentative"], [session.places, session.most_infants, session.venue, session.asks, session.pay_later, session.phase]
    assert_equal [Time.zone.local(2126, 12, 15, 10), Time.zone.local(2126, 12, 15, 12)], [session.starts_at, session.ends_at]
    assert_equal({"minor" => 1800, "infant" => 1800}, session.rates.to_h { [it.category, it.price] })
    assert_equal ["L'escola", "draft", "/activitats/l-escola-2126"], [session.newest_edition("ca").title, session.newest_edition("ca").state, session.path]
    assert_equal 1800, Term::NewSession.for(terms(:autumn_2126)).price
    assert_equal [:starts_at], Term::NewSession.new(term: terms(:autumn_2126), title: "L'escola", starts_at: "2126-12-15T25:00", ends_at: "2126-12-15T12:00", price: "1800").tap(&:validate).errors.attribute_names
  end

  test "a session without a price or that ends before it begins is not added" do
    added = Term::NewSession.new(term: terms(:autumn_2126), title: "L'escola", starts_at: "2126-12-15T10:00", ends_at: "2126-12-15T09:00")
    assert_no_difference("Activity.count") { assert_not added.save(by: members(:anna)) }
    assert_equal %i[price ends_at], added.errors.attribute_names
  end

  test "the first session of all asks what the Patufets need, and can be paid in cash" do
    activities(:castells).update! term: nil
    added = Term::NewSession.new(term: terms(:autumn_2126), title: "L'escola", starts_at: "2126-12-15T10:00", ends_at: "2126-12-15T12:00", price: 1500)
    assert_nil Term::NewSession.for(terms(:autumn_2126)).price
    assert added.save(by: members(:anna))
    assert_equal [%w[allergies children phone photos], %w[cash], %w[minor infant]], [added.activity.asks, added.activity.pay_later, added.activity.bands_on_offer]
  end

  private

  def copy_session(term)
    Activity.create!(term:, kind_name: "session", phase: "details", starts_at: "#{term.year}-04-10 10:00", ends_at: "#{term.year}-04-10 12:00", announced_at: 1.day.ago).tap do |session|
      Edition.create! owner: session, language: "ca", state: "live", version: 1, title: "Sessió", published_at: 1.day.ago
    end
  end
end
