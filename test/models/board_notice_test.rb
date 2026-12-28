require "test_helper"
require "support/sample_board_notices"

class BoardNoticeTest < ActiveSupport::TestCase
  include SampleBoardNotices

  DISCORD = Fake::DiscordGateway

  setup { BoardNotice.delete_all }

  test "every kind of notice has an example here" do
    assert_operator SAMPLES.size, :>=, 16
    assert_equal BoardNotice::Kind::ALL.keys.sort, SAMPLES.keys.sort
  end

  BoardNotice::Kind::ALL.each_key do |kind|
    test "#{kind}: says what happened and leads to the workspace, without a name, an address or a word of anybody" do
      subject = notice_of(kind).subject
      send_notices

      message = DISCORD.posts.sole
      assert_match(/\p{Lu}/, message[:content])
      assert_no_match(/translation missing|%\{/i, message.to_s)
      assert_match %r{\Ahttp://example.com/gestio/}, message[:components].sole[:components].last[:url]
      [*SECRETS, *texts_of(subject)].each { assert_not_includes message.to_json, it }
      assert_predicate BoardNotice.find_by!(kind:), :done?
    end
  end

  test "the sentences are filled in only with what can be on Discord" do
    sentences = I18n.t("gestio.board_notices.kinds", locale: :ca).values.flat_map { it.is_a?(Hash) ? it.values : it }

    assert_operator sentences.size, :>=, BoardNotice::Kind::ALL.size
    assert_empty sentences.flat_map { it.scan(/%{(\w+)}/) }.flatten.uniq - %w[activity amount count incident task]
  end

  test "a kind that nobody has written words for is refused" do
    assert_raises(ActiveRecord::RecordInvalid) { BoardNotice.create! kind: "birthday", subject: activities(:chestnuts) }
  end

  test "each one is sent once, with a number by which Discord knows it again" do
    notice = notice_of "message"
    3.times { send_notices }

    assert_equal 1, DISCORD.posts.size
    assert_equal [notice.id.delete("-").last(25), true], DISCORD.posts.sole.values_at(:nonce, :enforce_nonce)
  end

  test "what waits again before its notice could leave is told once" do
    old = notice_of("message")
    travel 1.minute
    recent = BoardNotice.create!(kind: "message", subject: old.subject)
    send_notices

    assert_equal %w[done done], [old, recent].map { it.reload.state }
    assert_equal recent.id.delete("-").last(25), DISCORD.posts.sole[:nonce]
  end

  test "one that waits for another try does not follow a later one that has left" do
    old = notice_of("message")
    DISCORD.fail_with ApplicationGateway::Unavailable.new("discord.com: 503")
    send_notices
    DISCORD.fail_with nil
    recent = BoardNotice.create!(kind: "message", subject: old.subject)
    send_notices
    travel 2.minutes
    send_notices

    assert_equal %w[done done], [old, recent].map { it.reload.state }
    assert_equal 1, DISCORD.posts.size
  end

  test "it reminds whoever is responsible of a message that is late" do
    DiscordAccount.link members(:bernat), outside_id: "42", name: "bernat"
    notice_of "late_message", subject_of("late_message").tap { it.assign members(:bernat) }
    send_notices
    assert_match(/\A<@42> /, DISCORD.posts.sole[:content])
    assert_equal ["42"], DISCORD.posts.sole[:allowed_mentions][:users]
  end

  test "it calls whoever has to answer, and nobody by what a text says" do
    DiscordAccount.link members(:bernat), outside_id: "42", name: "bernat"
    task = Task.create!(name: "Avisa @everyone", due_on: Date.current, responsible: members(:anna), second_responsible: members(:bernat))
    notice_of "task_due", task
    [conversation.tap { it.assign members(:bernat) }, conversation].each { |subject| subject.board_notices.sole.update! due_at: Time.current }
    send_notices

    assert_equal [["<@42> Per fer avui: Avisa @everyone", {parse: [], users: ["42"]}], ["<@42> Hi ha un missatge nou a la bústia.", {parse: [], users: ["42"]}],
      ["Hi ha un missatge nou a la bústia.", {parse: [], users: []}]],
      DISCORD.posts.map { it.values_at(:content, :allowed_mentions) }
  end

  test "an expense says the amount, the activity and how many warnings it has, and can be decided there" do
    expense = sent(total: 12_500, supplier: "Classe particular")
    notice_of "expense_sent", expense
    send_notices

    assert_equal "Una despesa espera que algú l'aprovi: 12.500 ¥, #{expense.activity.name}. Té #{expense.warnings.size} avisos: mira-la abans d'aprovar-la.", DISCORD.posts.sole[:content]
    assert_operator expense.warnings.size, :>, 1
    assert_equal ["approve:#{expense.id}:#{expense.version}", "refuse:#{expense.id}:#{expense.version}", nil], DISCORD.posts.sole[:components].sole[:components].pluck(:custom_id)
  end

  test "an expense from outside without an activity says so" do
    notice_of "expense_sent", sent_from_outside
    send_notices
    assert_match(/#{I18n.t "gestio.board_notices.no_activity", locale: :ca}/, DISCORD.posts.sole[:content])
  end

  test "an approval that a correction takes back is told again" do
    expense = approved
    BoardNotice.delete_all
    assert expense.correct(by: members(:anna), seen: expense.version, description: "Plats")
    assert_equal ["approved", []], [expense.state, expense.board_notices.pluck(:kind)]
    assert expense.correct(by: members(:anna), seen: expense.version, total: 900)
    assert_equal ["sent", ["expense_sent"]], [expense.state, expense.board_notices.pluck(:kind)]
  end

  test "one that somebody has dealt with meanwhile is not sent" do
    {"expense_sent" => -> { it.approve by: members(:bernat), seen: it.version }, "guest_notice" => -> { it.dismiss by: members(:anna) }, "incident" => :close.to_proc,
     "message" => -> { it.settle "no_answer", by: members(:anna), seen: it.mark }, "refund_request" => -> { it.grant_all by: members(:anna) }, "task_due" => -> { it.update! due_on: Date.tomorrow },
     "photos_sent" => -> { it.album.photos.held.each(&:destroy!) }, "activity_cancelled" => :take_up_again.to_proc, "late_message" => -> { it.settle "no_answer", by: members(:anna), seen: it.mark }, "sold_out" => -> { it.update! places: it.places + 1 },
     "refund_list" => ->(activity) { Activity::RefundList.new(activity).then { it.confirm by: members(:anna), seen: it.mark } }}.each do |kind, deal_with|
      subject = subject_of(kind)
      assert BoardNotice::Kind[kind].waits?(subject), kind
      instance_exec(subject, &deal_with)
      subject.reload
      assert_not BoardNotice::Kind[kind].waits?(subject), kind
    end

    notice = notice_of("message")
    notice.subject.settle "no_answer", by: members(:anna), seen: notice.subject.mark
    send_notices
    assert_empty DISCORD.sent
    assert_predicate notice.reload, :done?
  end

  test "while the part is off nothing is asked of Discord, and what is older than a day is not sent afterwards" do
    Part[:discord].switch_off
    old = notice_of("message")
    travel 23.hours
    recent = BoardNotice.create!(kind: "message", subject: old.subject)
    send_notices
    old.carry_out
    assert_empty DISCORD.sent
    assert_empty Incident.all

    travel 2.hours
    Part[:discord].switch_on
    send_notices
    assert_equal 1, DISCORD.posts.size
    assert_equal %w[pending done], [old, recent].map { it.reload.state }
  end

  test "without a key nothing is asked, and nothing fails" do
    notice_of "message"
    on_the_server(discord_application_id: "1", discord_public_key: "x", discord_bot_token: "x") { send_notices }

    assert_empty Incident.all
    assert_predicate BoardNotice.sole, :pending?
  end

  test "what waits for the guests has a second notice the day before, unless a member approved it" do
    starts = activities(:chestnuts).starts_at
    travel_to starts - 5.days
    mail = subject_of("guest_notice")
    BoardNotice.delete_all
    BoardNotice.create! [{kind: "guest_notice", subject: mail}, {kind: "guest_notice_tomorrow", subject: mail, due_at: starts - 1.day}]
    send_notices
    assert_equal ["Un correu sobre «Castanyada» espera que algú l'aprovi."], DISCORD.posts.pluck(:content)

    travel_to starts - 1.day - 1.minute
    send_notices
    assert_equal 1, DISCORD.posts.size
    travel 1.minute
    send_notices
    assert_equal "Falta un dia per a «Castanyada», i un correu per a la gent encara espera que algú l'aprovi.", DISCORD.posts.last[:content]
  end

  test "many leave little by little, the oldest first" do
    notice_of "task_due", Task.create!(name: "Tasca 0", due_on: Date.current)
    (1..6).each { |number| BoardNotice.create! kind: "task_due", subject: Task.create!(name: "Tasca #{number}", due_on: Date.current), due_at: number.seconds.from_now }
    travel 1.minute
    send_notices
    assert_equal (0..4).map { "Per fer avui: Tasca #{it}" }, DISCORD.posts.pluck(:content)
    send_notices
    assert_equal 7, DISCORD.posts.size
  end

  test "Discord that refuses is one incident without a notice of its own, and all of them leave when it works" do
    first = notice_of("message")
    second = BoardNotice.create!(kind: "message", subject: conversation("Vull saber l'horari").tap { it.board_notices.delete_all })
    DISCORD.fail_with ApplicationGateway::Refused.new("discord.com: 403")
    send_notices
    assert_equal ["board_notice", 2, "Un avís que no ha pogut sortir cap a Discord"], Incident.sole.then { [it.kind, it.times, it.label] }
    assert_equal 2, BoardNotice.count

    DISCORD.fail_with nil
    assert Incident.sole.try_again
    2.times { send_notices }
    assert_equal %w[done done], [first, second].map { it.reload.state }
    assert_equal 2, DISCORD.posts.size
    assert_predicate Incident.sole.closed_at, :present?
  end

  test "one that is not sent any more says nothing about whether Discord works" do
    failed = notice_of("message")
    DISCORD.fail_with ApplicationGateway::Refused.new("discord.com: 403")
    send_notices
    dealt_with = BoardNotice.create!(kind: "task_due", subject: Task.create!(name: "Tasca", due_on: Date.current, done_at: Time.current))
    send_notices

    assert_equal %w[failed done], [failed, dealt_with].map { it.reload.state }
    assert_nil Incident.sole.closed_at
  end

  test "one that failed more than a day ago stays as it is when Discord works again" do
    old = notice_of("message")
    DISCORD.fail_with ApplicationGateway::Refused.new("discord.com: 403")
    send_notices
    DISCORD.fail_with nil
    travel 25.hours
    BoardNotice.create! kind: "message", subject: old.subject
    2.times { send_notices }

    assert_equal 1, DISCORD.posts.size
    assert_predicate old.reload, :failed?
  end

  test "a failure that passes is tried again" do
    notice = notice_of("message")
    DISCORD.fail_with ApplicationGateway::Unavailable.new("discord.com: 429")
    send_notices
    assert_equal ["pending", 1], notice.reload.values_at(:state, :attempts)

    DISCORD.fail_with nil
    travel 1.minute
    send_notices
    assert_equal 1, DISCORD.posts.size
    assert_empty Incident.all
  end

  private

  # Everything that its row says, but the name of a task, which is meant to be read.
  def texts_of(subject)
    texts = subject.class.columns.select { it.type.in? %i[string text] }.map(&:name).grep_v(/(\A|_)(id|type)\z/)
    subject.attributes.slice(*texts).except(*("name" if subject.is_a?(Task))).values.compact_blank.select { it.length > 3 }
  end
end
