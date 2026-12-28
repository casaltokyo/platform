require "test_helper"

class NewsletterIssueTest < ActiveSupport::TestCase
  setup { @anna = members(:anna) }

  test "a new one begins with the activities that are announced, then those with only a date, then the rest" do
    blocks = NewsletterIssue.new.first_blocks("ca")

    assert_equal ["<h2>Properes activitats</h2>", activities(:chestnuts).id, "<h2>I de cara a l'hivern…</h2>", activities(:dinner).id,
      "<h2>Novetats</h2><p>[Escriu aquí les novetats, o esborra aquest bloc]</p>", "<h2>També us pot interessar</h2><p>[Escriu aquí el que pugui interessar, o esborra aquest bloc]</p>"], blocks.map { it[:body] || it[:activity_id] }
  end

  test "it has only the activities with a text in its language, and no heading without one below" do
    assert_equal [activities(:chestnuts).id], NewsletterIssue.new.first_blocks("ja").filter_map { it[:activity_id] }
    assert_equal 4, NewsletterIssue.new.first_blocks("ja").size
  end

  test "while the activities are off it begins with none, because their pages are not there" do
    parts(:activities).switch_off
    assert_equal ["<h2>Novetats</h2>", "<h2>També us pot interessar</h2>"], NewsletterIssue.new.first_blocks("ca").map { it[:body][/<h2>.*<\/h2>/] }
  end

  test "it has none that is cancelled" do
    activities(:chestnuts).update_columns cancelled_at: 1.day.ago
    assert_equal [activities(:dinner).id], NewsletterIssue.new.first_blocks("ca").filter_map { it[:activity_id] }
  end

  test "each activity goes in the issue of the people that its kind is for" do
    activities(:chestnuts).update_columns kind_name: Activity::Kind.names { it.newsletter == :own_list }.first

    assert_equal [[activities(:dinner)], [activities(:dinner)], activities(:chestnuts, :castells), activities(:chestnuts, :castells)].map { it.map(&:id) },
      %w[general activities classes patufets].map { |subject| NewsletterIssue.new(subject:).first_blocks("ca").filter_map { it[:activity_id] } }
  end

  test "the season of what comes later is the one of its month" do
    seasons = {"2126-03-01" => "la primavera", "2126-06-01" => "l'estiu", "2126-11-30" => "la tardor", "2127-01-10" => "l'hivern"}
    seasons.each do |day, season|
      activities(:dinner).update_columns starts_at: "#{day} 18:00", ends_at: "#{day} 21:00"
      assert_includes NewsletterIssue.new.first_blocks("ca").pluck(:body), "<h2>I de cara a #{season}…</h2>"
    end
  end

  test "what nobody has written yet cannot be approved" do
    issue = NewsletterIssue.create!
    draft = write(issue, issue.first_blocks("ca"))
    assert_equal ["Escriu aquí les novetats, o esborra aquest bloc", "Escriu aquí el que pugui interessar, o esborra aquest bloc"], issue.gaps(draft)
    assert_not draft.publish(by: @anna)

    draft = write(issue, issue.first_blocks("ca").reject { it[:body]&.include? "[" })
    assert draft.publish(by: @anna)
  end

  test "a link to a place of the page itself cannot be approved, because a mail has no page around it" do
    issue = NewsletterIssue.create!
    {text: {body: "<p><a href='LINK'>Vine</a></p>"}, button: {label: "Vine", link: "LINK", colour: "yellow"}, picture: {photo_id: photos(:hill).id, link: "LINK"}}.each do |kind, fields|
      with = ->(link, **more) { write(issue, [{kind: kind.to_s, **fields.transform_values { it.sub "LINK", link }, **more}]) }

      draft = with.call("#inscripcio")
      assert_not draft.publish(by: @anna), kind
      assert_match(/comença amb #/, draft.blocks.sole.errors.full_messages.sole)
      assert with.call("#inscripcio", hidden: true).ready_to_publish?, kind
      assert with.call("/contacte#on-som").ready_to_publish?, kind
    end
  end

  test "the first one is prepared once, in both languages, and says that the site is new and why the person gets it" do
    2.times { NewsletterIssue.write_welcome }
    issue = NewsletterIssue.welcome.sole
    texts = %w[ca ja].index_with { issue.newest_edition(it) }

    assert_equal %w[draft draft], texts.values.map(&:state)
    assert_match(/web nova.*El reps perquè ja rebies els correus del Casal, o perquè t'hi has apuntat/, texts["ca"].words)
    assert_match(/ウェブサイトが新しくなりました.*これまでカザルからのメールを受け取っていた方と、ウェブサイトでニュースレターに登録した方/, texts["ja"].words)
    assert_not issue.destroy
    assert texts.values.all? { it.publish(by: @anna) }
  end

  test "preparing the database writes the first one" do
    require "rake"
    Rails.application.load_tasks unless Rake::Task.task_defined?("db:prepare")
    Rake::Task["db:prepare"].actions.last.call

    assert NewsletterIssue.welcome.exists?
  end

  test "a copy goes to the same people and is no welcome" do
    NewsletterIssue.write_welcome
    assert_equal ["activities", nil], newsletter_issues(:autumn).duplicate(by: @anna).then { [it.subject, it.purpose] }
    assert_nil NewsletterIssue.welcome.sole.duplicate(by: @anna).purpose
  end

  private

  def write(issue, blocks) = issue.save_draft("ca", seen: issue.newest_edition("ca")&.mark, by: @anna, title: "Butlletí", blocks:)
end
