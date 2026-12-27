require "test_helper"
require "support/edge_purges"
require "support/sample_pages"

class EdgePurgeTest < ActiveJob::TestCase
  include EdgePurges

  setup { travel_to Time.zone.local(2027, 3, 1, 10, 0, 5) }

  test "a new, a changed and a deleted record purge their own pages and the lists" do
    post = SamplePost.named("a")
    assert_equal [tag(post), "sp-list"].sort, waiting

    [-> { post.update! kind: "b" }, -> { post.destroy! }].each do |change|
      EdgePurge.delete_all
      change.call
      assert_equal [tag(post), "sp-list"].sort, waiting
    end
  end

  test "a record that is loaded outside a public page is not asked for its tags" do
    SamplePost.named "a"

    assert_equal ["a"], SamplePost.where(subject_id: "none").select(:kind).map(&:kind)
  end

  test "a piece of another record purges only that one" do
    post = SamplePost.named("a")
    EdgePurge.delete_all
    piece = Class.new(ApplicationRecord) do
      self.table_name = "board_notices"
      include PubliclyShown

      define_method(:edge_tags) { post.edge_tags }
      def self.name = "Piece"
    end
    piece.create! kind: "b", subject_type: "Part", subject_id: "none"

    assert_equal [tag(post)], waiting
  end

  test "a piece that moves purges its old owner too" do
    owners = %w[a b].map { SamplePost.named it }
    moved = SamplePiece.create! kind: "b", subject_type: "Part", subject_id: owners.first.id
    EdgePurge.delete_all
    moved.save!
    assert_empty waiting
    moved.update! subject_id: owners.last.id

    assert_equal owners.map { tag it }.sort, waiting
  end

  test "a model that does not say how it is shown is an error" do
    undecided = Class.new(ApplicationRecord) do
      self.table_name = "board_notices"
      include PubliclyShown

      def self.name = "Undecided"
    end

    assert_match "Undecided", assert_raises(RuntimeError) { undecided.create! kind: "b", subject_type: "Part", subject_id: "none" }.message
  end

  test "a save that changes nothing purges nothing" do
    post = SamplePost.named("a")
    EdgePurge.delete_all
    post.save!

    assert_empty waiting
  end

  test "a change followed by a save without changes, in one transaction, still purges" do
    post = SamplePost.named("a")
    EdgePurge.delete_all
    SamplePost.transaction do
      post.update! kind: "b"
      post.save!
    end

    assert_includes waiting, tag(post)
  end

  test "a save that is undone purges nothing" do
    SamplePost.transaction do
      SamplePost.named "a"
      assert_not_empty waiting
      raise ActiveRecord::Rollback
    end
    let_pass 1.minute

    assert_empty waiting
    assert_empty purges
  end

  test "the first purge leaves at once, and the closing one 30 seconds later" do
    post = SamplePost.named("a")
    run_due_jobs
    assert_equal [[tag(post), "sp-list"].sort], purges.map(&:sort)

    let_pass 29.seconds
    assert_equal 1, purges.size

    let_pass 1.second
    assert_equal [[tag(post), "sp-list"].sort] * 2, purges.map(&:sort)

    let_pass 2.minutes
    assert_equal 2, purges.size
  end

  test "a later closing purge takes the place of an earlier one for the same tag" do
    EdgePurge.ask ["po-1", "po-2"]
    let_pass 16.seconds
    EdgePurge.ask ["po-1"]
    let_pass 1.second
    assert_equal %w[po-1 po-2], EdgePurge.closing.pluck(:tag).sort

    let_pass 1.minute
    assert_equal 3, purges.flatten.count("po-1")
    assert_equal 2, purges.flatten.count("po-2")
  end

  test "a closing purge of the site takes the place of all earlier ones" do
    EdgePurge.ask ["po-1"]
    let_pass 16.seconds
    EdgePurge.ask_for_everything
    let_pass 1.second

    assert_equal %w[fi-all site], EdgePurge.closing.pluck(:tag).sort
  end

  test "20 saves in a minute send at most 4 purges, and the last one follows the last save" do
    post = SamplePost.named("0")
    20.times do |number|
      post.update! kind: number.to_s
      run_due_jobs
      let_pass 3.seconds
    end

    assert_operator purges.size, :>, 1
    assert_operator busiest_minute, :<=, 4
    last_save = post.updated_at
    let_pass 15.seconds
    assert EdgeRequest.where(claimed_at: last_save..).any? { it.tags.include? tag(post) }
    assert_empty EdgePurge.change
  end

  test "no minute has more than 4 requests, however many tags wait" do
    EdgePurge.ask Array.new(EdgePurge::MOST_TAGS) { "x#{it}" }
    run_due_jobs
    let_pass 3.minutes

    assert_equal EdgePurge::MOST_TAGS, purges.first(4).flatten.uniq.size
    assert purges.all? { it.size <= 100 }
    assert_equal 4, busiest_minute
  end

  test "more than 400 tags become one purge of the site" do
    EdgePurge.ask Array.new(EdgePurge::MOST_TAGS + 1) { "x#{it}" }
    run_due_jobs

    assert_equal [["site"]], purges
    let_pass 1.minute
    assert_equal [["site"]] * 2, purges
  end

  test "a purge of all the pages leaves the files stored, and the reverse" do
    EdgePurge.ask ["site", "po-1", "fi-1"]
    run_due_jobs
    assert_equal [%w[fi-1 site]], purges.map(&:sort)
    assert_equal %w[fi-1 site], EdgePurge.closing.pluck(:tag).sort

    let_pass 1.minute
    Fake::CloudflareGateway.sent.clear
    EdgePurge.ask ["po-1", *Array.new(EdgePurge::MOST_TAGS + 1) { "fi-#{it}" }]
    run_due_jobs
    assert_equal [%w[fi-all po-1]], purges.map(&:sort)
    let_pass 1.minute
    assert_equal [%w[fi-all po-1]] * 2, purges.map(&:sort)
    assert_empty EdgePurge.all
  end

  test "an import of 150 posts sends one purge of the site" do
    assert_difference -> { SamplePost.count }, 150 do
      EdgePurge.once_for_everything { 150.times { SamplePost.named it.to_s } }
    end
    assert_equal ["site"], waiting
    run_due_jobs
    assert_equal [["site"]], purges
  end

  test "an import that breaks still purges what it had saved" do
    assert_raises(RuntimeError) do
      EdgePurge.once_for_everything do
        SamplePost.named "a"
        raise "broken"
      end
    end

    assert_equal ["site"], waiting
  end

  test "what the clock changes during an import is still written down" do
    EdgePurge.once_for_everything { EdgePurge.ask_at 1.day.from_now, ["ev-1"] }

    assert_equal ["ev-1", "site"], waiting
  end

  test "a tag for midnight is out within the minute, also when edits just used their requests" do
    travel_to Time.zone.local(2027, 3, 1, 23, 59, 0)
    EdgePurge.ask_at Time.zone.local(2027, 3, 2), ["ev-1"]
    post = SamplePost.named("0")
    59.times do
      post.update! kind: it.to_s
      let_pass 1.second
    end
    assert_empty purges.flatten & ["ev-1"]

    assert_not EdgeRequest.turn_free?
    let_pass 1.second
    assert_includes purges.flatten, "ev-1"
    assert EdgeRequest.exists?(by_clock: true)
  end

  test "many tags for the same moment share one job" do
    midnight = Time.zone.local(2027, 3, 2)

    assert_enqueued_jobs 1, only: EdgePurgeJob do
      150.times { EdgePurge.ask_at midnight, ["ev-#{it}"] }
    end
    assert_enqueued_jobs(1, only: EdgePurgeJob) { EdgePurge.ask_at midnight + 1.second, ["ev-1"] }

    travel_to midnight
    let_pass 1.minute
    assert_equal 150, purges.flatten.uniq.grep(/ev/).size
  end

  test "a tag for a later second does not leave with the others" do
    EdgePurge.ask_at 10.minutes.from_now, ["ev-1"]
    EdgePurge.ask ["po-1"]
    let_pass 9.minutes
    assert_equal ["po-1"], purges.flatten.uniq

    let_pass 1.minute
    assert_includes purges.flatten, "ev-1"
  end

  test "a tag that waits for two moments leaves at both" do
    [1, 3].each { EdgePurge.ask_at it.minutes.from_now, ["ev-1"] }
    let_pass 2.minutes
    assert_equal 2, purges.count(["ev-1"])

    let_pass 2.minutes
    assert_equal 4, purges.count(["ev-1"])
  end

  test "what the clock changes takes one extra request a minute at most" do
    3.times { EdgePurge.ask_at (20 + 17 * it).seconds.from_now, ["ev-#{it}"] }
    post = SamplePost.named("0")
    90.times do
      post.update! kind: it.to_s
      let_pass 1.second
    end

    assert_equal 1, EdgeRequest.where(by_clock: true).count
    assert_empty %w[ev-0 ev-1 ev-2] - purges.flatten
    assert_operator busiest_minute, :<=, 5
  end

  test "what the clock changes is written down while the public site is off, and leaves only when it is on" do
    Part[:public_site].switch_off
    let_pass 1.minute
    Fake::CloudflareGateway.sent.clear
    EdgePurge.ask_at 1.minute.from_now, ["ev-1"]
    EdgePurge.ask_at 3.minutes.from_now, ["ev-2"]
    let_pass 2.minutes
    assert_empty purges

    Part[:public_site].switch_on
    let_pass 2.minutes
    assert_includes purges.flatten, "ev-2"
    assert_not_includes purges.flatten, "ev-1"
  end

  test "a purge of the site does not swallow a tag for a later second" do
    EdgePurge.ask_at 10.minutes.from_now, ["ev-1"]
    EdgePurge.ask ["site"]
    let_pass 9.minutes
    assert_equal ["site"], purges.flatten.uniq

    let_pass 1.minute
    assert_includes purges.flatten, "ev-1"
  end

  test "a job that was lost does not lose the tag" do
    EdgePurge.ask ["po-1"]
    clear_enqueued_jobs
    let_pass 1.minute

    assert_includes purges.flatten, "po-1"
  end

  test "when Cloudflare does not answer, the request is tried again, in its turn" do
    Fake::CloudflareGateway.fail_with ApplicationGateway::Unavailable.new("no answer")
    EdgePurge.ask ["po-1"]
    run_due_jobs
    request = EdgeRequest.sole
    assert_predicate request, :pending?

    Fake::CloudflareGateway.fail_with nil
    travel_to request.due_at
    EdgeRequest.create! tags: ["po-2"], state: "done", claimed_at: Time.current
    assert_not request.reload.claim

    travel EdgeRequest::EVERY
    assert request.claim
  end

  test "requests whose workers come late do not leave together" do
    late = Array.new(3) { EdgeRequest.create! tags: ["x#{it}"], created_at: it.minutes.ago }
    run_due_jobs
    assert_equal 1, purges.size

    let_pass 75.seconds
    assert_equal late.flat_map(&:tags).sort, purges.flatten.sort
    assert_operator busiest_minute, :<=, 4
  end

  test "while Cloudflare does not answer, one request waits for it and no other leaves" do
    hanging = EdgeRequest.create! tags: ["po-1"]
    assert hanging.claim
    travel 80.seconds
    EdgePurge.ask ["po-2"]
    EdgePurge.send_due
    assert_equal [hanging], EdgeRequest.all.to_a
    assert_not EdgeRequest.create!(tags: ["po-3"]).claim

    travel 45.seconds
    assert EdgeRequest.last.claim
  end

  test "a try that is due just after another request leaves when its turn comes" do
    failed = EdgeRequest.create! tags: ["po-1"], due_at: 5.seconds.from_now
    EdgeRequest.create!(tags: ["po-2"]).then { it.claim && it.finish }
    travel 5.seconds
    assert_equal 10.seconds.from_now, EdgeRequest.next_turn
    clear_enqueued_jobs
    UnfinishedWorkJob.perform_now

    assert_enqueued_with job: CarryOutJob, args: [failed], at: 10.seconds.from_now
  end

  test "a request that no worker has yet keeps new tags waiting" do
    EdgePurge.ask ["po-1"]
    EdgePurge.send_due
    travel 1.minute
    EdgePurge.ask ["po-2"]
    EdgePurge.send_due

    assert_equal 1, EdgeRequest.count
    assert_operator EdgeRequest.next_turn, :>, Time.current
  end

  test "a request that failed gets its next try although edits go on" do
    Fake::CloudflareGateway.fail_with ApplicationGateway::Unavailable.new("no answer")
    EdgePurge.ask ["po-1"]
    run_due_jobs
    Fake::CloudflareGateway.fail_with nil
    post = SamplePost.named("0")
    130.times do
      post.update! kind: it.to_s
      let_pass 1.second
    end

    assert_includes EdgeRequest.done.flat_map(&:tags), "po-1"
    assert_operator busiest_minute, :<=, 5
  end

  test "a refused request leaves an incident with a name for the board" do
    Fake::CloudflareGateway.fail_with ApplicationGateway::Refused.new("api.cloudflare.com: 403")
    EdgePurge.ask ["po-1"]
    run_due_jobs

    assert_predicate EdgeRequest.sole, :failed?
    assert_equal "edge_request", Incident.sole.kind
    %w[edge_request edge_purge_job].each { assert I18n.exists?("gestio.incidents.what.#{it}", :ca), it }
  end

  test "requests that are refused share one incident, and the first that works purges the site for all" do
    Fake::CloudflareGateway.fail_with ApplicationGateway::Refused.new("api.cloudflare.com: 403")
    %w[po-1 po-2].each do |tag|
      EdgePurge.ask [tag]
      let_pass 20.seconds
    end
    assert_operator EdgeRequest.failed.count, :>, 1
    assert_equal EdgeRequest.failed.count, Incident.sole.times

    Fake::CloudflareGateway.fail_with nil
    EdgePurge.delete_all
    Incident.sole.try_again
    let_pass 1.minute

    assert_predicate Incident.sole.closed_at, :present?
    assert_empty EdgeRequest.failed
    assert_includes purges.map(&:sort), %w[fi-all site]
  end

  test "a request that failed keeps its turn when another one works right after it" do
    failed = EdgeRequest.create!(tags: ["po-1"], state: "failed", claimed_at: Time.current)
    let_pass 1.second
    EdgeRequest.create!(tags: ["ev-1"], by_clock: true).carry_out

    assert_predicate failed.reload, :done?
    assert_not EdgeRequest.turn_free?
  end

  test "requests that failed stay until the purge that replaces them is written down" do
    failed = EdgeRequest.create!(tags: ["po-1"], state: "failed")
    last = EdgeRequest.create! tags: ["po-2"]
    asking = EdgePurge.method(:ask_for_everything)
    EdgePurge.define_singleton_method(:ask_for_everything) { raise ActiveRecord::StatementTimeout }
    last.carry_out

    assert_equal [failed], EdgeRequest.failed.to_a
    assert_predicate last.reload, :pending?
  ensure
    EdgePurge.define_singleton_method :ask_for_everything, asking
  end

  test "tags wait until the request that takes them is written down" do
    EdgePurge.ask ["po-1"]
    create = EdgeRequest.method(:create!)
    EdgeRequest.define_singleton_method(:create!) { |**| raise ActiveRecord::StatementTimeout }

    assert_raises(ActiveRecord::StatementTimeout) { EdgePurge.send_due }
    assert_equal [["po-1", "change"]], EdgePurge.pluck(:tag, :reason)
  ensure
    EdgeRequest.define_singleton_method :create!, create
  end

  test "requests that were sent are forgotten after a day" do
    EdgeRequest.create! tags: ["a"], state: "done", updated_at: 2.days.ago
    kept = [EdgeRequest.create!(tags: ["b"], state: "done"), EdgeRequest.create!(tags: ["c"], state: "failed", updated_at: 2.days.ago)]
    RetentionJob.perform_now

    assert_equal kept.map(&:id).sort, EdgeRequest.ids.sort
  end

  test "switching a part on or off purges every page" do
    [-> { Part[:newsletter].switch_off }, -> { Part[:newsletter].switch_on }].each do |switch|
      EdgePurge.delete_all
      switch.call
      assert_equal ["site"], waiting
    end
  end

  test "the public site is purged when it goes off, and from then on nothing is" do
    Part[:public_site].switch_off
    run_due_jobs
    assert_equal [%w[fi-all site]], purges.map(&:sort)

    let_pass 1.minute
    assert_equal [%w[fi-all site]] * 2, purges.map(&:sort)

    SamplePost.named "a"
    Part[:newsletter].switch_off
    assert_empty waiting

    Part[:public_site].switch_on
    assert_equal %w[fi-all site], waiting
  end

  test "models that pages show have different codes" do
    Rails.autoloaders.main.eager_load_dir Rails.root.join("app/models").to_s
    shown = ApplicationRecord.descendants.select { it.include? PubliclyShown }
    codes = shown.map(&:edge_code) - [EdgeTags::SITE, nil] + [EdgeTags::ONE_FILE.delete("-")]

    assert_includes shown, Part
    assert_equal codes.uniq, codes
    assert codes.all? { it.match?(/\A[a-z]{2}\z/) }
  end

  private

  def waiting = EdgePurge.pluck(:tag).sort

  def busiest_minute
    times = EdgeRequest.pluck(:claimed_at)
    times.map { |start| times.count { it >= start && it < start + 1.minute } }.max
  end

  def tag(post) = "sp-#{post.id.last 12}"
end
