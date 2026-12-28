require "test_helper"
require "support/newsletter_readers"
require "support/patufets"

class GuestNoticeFamiliesTest < ActiveSupport::TestCase
  include NewsletterReaders
  include Patufets

  setup do
    two_weeks_before_the_session
    @term = @session.term
    @jordi = contacts(:jordi).tap { it.update! language: "ja" }
    translate @session, "人間の塔"
  end

  test "the calendar of a term is one mail for each adult of a family, in their language, with every session that is to come" do
    second = another_session("Els gegants", "巨人", at: Time.zone.local(2027, 2, 14, 10))
    cancelled = another_session("Anul·lada", "中止", at: Time.zone.local(2027, 2, 21, 10))
    cancelled.cancel by: members(:anna)
    travel_to(Time.zone.local(2027, 1, 1)) { another_session("Ja feta", "終了", at: Time.zone.local(2027, 1, 3, 10)) }
    @term.sessions.create!(kind_name: "session", starts_at: Time.zone.local(2027, 3, 7, 10), ends_at: Time.zone.local(2027, 3, 7, 12)).save_draft "ca", seen: nil, by: members(:anna), title: "Sense anunciar", blocks: [{kind: "text"}]
    Contact.create!(name: "Sense família", email_address: "sola@example.com")
    send_to_families GuestNotice.waiting_for(@term, "calendar")

    assert_equal %w[jordi@example.com merce@example.com], mails.flat_map(&:to).sort
    to_merce, to_jordi = mail_to("merce"), mail_to("jordi")
    [to_merce.text_part, to_merce.html_part].each do |part|
      ["El cos i els castells", "24 de gen.", "Els gegants", "14 de febr.", "10:00", "/patufets/programacio"].each { assert_includes part.decoded, it }
      ["Anul·lada", "Ja feta", "Sense anunciar"].each { assert_not_includes part.decoded, it }
    end
    ["人間の塔", "巨人", "/ja/patufets/programacio"].each { assert_includes to_jordi.text_part.decoded, it }
    assert_equal ["Calendari dels Patufets: Tardor 2126", "Casal Patufetの日程：2126年秋"], [to_merce, to_jordi].map(&:subject)
    assert second.guest_notices.none?
  end

  test "the details of a session are the same for every family, and whoever gets them from somebody else sees no child" do
    session_confirmed @pau
    send_to_families GuestNotice.waiting_for(@session, "details")
    mail = mail_to("merce")

    [mail.text_part, mail.html_part].each do |part|
      ["El cos i els castells", "24 de gener", venues(:hall).name(:ca), "1.500 ¥ per criatura", "/activitats/els-castells-2126/inscripcio"].each { assert_includes part.decoded, it }
      [/Pau|Laia|Nil|Mercè|Cacauets/, /la-meva-inscripcio/].each { assert_no_match it, part.decoded }
      assert_equal 1, part.decoded.scan("secret=").size, "only the way to stop these mails is of one person"
      assert_match %r{patufets/correus\?secret=}, part.decoded
    end
    secret = CGI.unescape(mail.text_part.decoded[/secret=(\S+)/, 1])
    assert_equal contacts(:merce), Identity.from_family_messages(secret).contact
    assert_nil Identity.from_newsletter(secret), "whoever gets it from somebody else cannot change what that person reads"
  end

  test "the letter of the page is in the details" do
    @session.save_draft "ca", seen: @session.newest_edition("ca").mark, by: members(:anna), title: "Els castells", blocks: [{kind: "text", body: "<p>Porteu <strong>faixa</strong> &amp; berenar.</p><p>Fins aviat!</p>"}]
    @session.newest_edition("ca").publish by: members(:anna)
    send_to_families GuestNotice.waiting_for(@session.reload, "details")

    assert_match(/Porteu faixa & berenar\.\s+Fins aviat!/, mail_to("merce").text_part.decoded)
    assert_includes mail_to("merce").html_part.decoded, "Porteu faixa &amp; berenar."
  end

  test "the words inside a coloured band are in the details too" do
    @session.save_draft "ca", seen: @session.newest_edition("ca").mark, by: members(:anna), title: "Els castells",
      blocks: [{kind: "band", colour: "yellow", columns: [[{kind: "text", body: "<p>Porteu faixa.</p>"}]]}]
    @session.newest_edition("ca").publish by: members(:anna)
    send_to_families GuestNotice.waiting_for(@session.reload, "details")
    assert_match(/Porteu faixa\./, mail_to("merce").text_part.decoded)
  end

  test "a change reaches the families that had been told of the session, and whoever signed up gets only the one with the booking" do
    move
    assert_empty @session.guest_notices, "nobody knew of it"

    send_to_families GuestNotice.waiting_for(@term, "calendar")
    session_confirmed @pau
    travel 1.minute
    Fake::PostmarkGateway.sent.clear
    move
    notice = @session.reload.guest_notices.change.sole
    assert_equal [1, [@jordi]], [notice.tasks.undone.count, notice.families.to_a]
    send_to_families notice

    assert_equal %w[jordi@example.com merce@example.com], mails.flat_map(&:to).sort
    assert_match(/la-meva-inscripcio/, mail_to("merce").text_part.decoded)
    assert_no_match(/la-meva-inscripcio|Pau/, mail_to("jordi").text_part.decoded)
    assert_match(/変更前：/, mail_to("jordi").text_part.decoded)
  end

  test "a change that is undone needs no mail, unless the families were told of the session in between" do
    send_to_families GuestNotice.waiting_for(@term, "calendar")
    first = @session.starts_at
    travel 1.minute
    @session.update! starts_at: first - 1.hour
    travel 1.minute
    @session.update! starts_at: first
    assert_empty @session.guest_notices.reload

    travel 1.minute
    @session.update! starts_at: first - 1.hour
    travel 1.minute
    send_to_families GuestNotice.waiting_for(@session, "details")
    travel 1.minute
    @session.update! starts_at: first
    notice = @session.guest_notices.change.sole
    assert_equal [first - 1.hour, 2], [notice.before.starts_at, notice.families.count]
  end

  test "whoever had signed up before a change that is undone is told again, when the families heard of it in between" do
    first = @session.starts_at
    session_confirmed @pau
    travel 1.minute
    Activity.find(@session.id).update! starts_at: first - 1.hour
    travel 1.minute
    send_to_families GuestNotice.waiting_for(@session.reload, "details")
    travel 1.minute
    Activity.find(@session.id).update! starts_at: first

    assert_equal %w[jordi merce], @session.reload.guest_notices.change.sole.families.map { it.email_address[/\w+/] }.sort
  end

  test "the details of a session that left its term reach nobody, also when they were approved" do
    notice = GuestNotice.waiting_for(@session, "details")
    for_everybody do
      assert notice.send_out(by: members(:anna), seen: notice.sending_mark)
      @session.reload.update! term: nil
      GuestNotice::Batch.unfinished.each(&:carry_out)
      assert_equal %i[nobody], GuestNotice.waiting_for(Activity.find(@session.id), "details").obstacles
    end

    assert_empty mails
  end

  test "a calendar that leaves late still goes out when one of its sessions is over, and not when one has changed" do
    another_session("Els gegants", "巨人", at: Time.zone.local(2027, 2, 14, 10))
    notice = GuestNotice.waiting_for(@term, "calendar")
    for_everybody { assert notice.send_out(by: members(:anna), seen: notice.sending_mark) }

    travel_to @session.ends_at + 1.hour
    assert_predicate again(notice).sole, :still_true?
    @term.sessions.order(:starts_at).last.update! starts_at: Time.zone.local(2027, 2, 14, 11)
    assert_not_predicate again(notice).sole, :still_true?

    travel_to Time.zone.local(2027, 3, 1)
    assert_not_predicate again(notice).sole, :still_true?, "none of its sessions is still to come"
  end

  test "a change of a session that visitors cannot open has no link to it" do
    send_to_families GuestNotice.waiting_for(@term, "calendar")
    travel 1.minute
    move
    Fake::PostmarkGateway.sent.clear
    @session.reload.update! hidden_at: Time.current
    send_to_families @session.guest_notices.change.sole

    assert_match(/Abans|Hem canviat/, mail_to("merce").text_part.decoded)
    assert_no_match(/els-castells/, mail_to("merce").text_part.decoded)
  end

  test "a session that is cancelled is told to the families, and its details do not leave" do
    send_to_families GuestNotice.waiting_for(@term, "calendar")
    details = GuestNotice.waiting_for(@session, "details")
    booking = session_confirmed @pau
    assert booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna))
    @session.reload.cancel by: members(:anna)

    assert_not GuestNotice.exists?(details.id)
    Fake::PostmarkGateway.sent.clear
    send_to_families @session.guest_notices.cancellation.sole
    assert_includes mail_to("jordi").text_part.decoded, "中止"
    assert_match(/Et tornarem tot el que has pagat/, mail_to("merce").text_part.decoded)
    assert_predicate Activity::RefundList.new(@session), :any?
  end

  test "whoever stopped these mails, or has no child saved, gets none, but still hears of a booking" do
    @jordi.stop_family_messages
    send_to_families GuestNotice.waiting_for(@term, "calendar")
    assert_equal %w[merce@example.com], mails.flat_map(&:to)

    session_confirmed @pau, by: @jordi
    travel 1.minute
    Fake::PostmarkGateway.sent.clear
    move
    send_to_families @session.guest_notices.change.sole
    assert_equal %w[jordi@example.com merce@example.com], mails.flat_map(&:to).sort

    @session.bookings.each { assert it.cancel }
    @family.children.each(&:destroy!)
    assert_empty Contact.hearing_of_patufets
  end

  test "somebody who stops these mails after the approval gets none" do
    notice = GuestNotice.waiting_for(@term, "calendar")
    for_everybody do
      assert notice.send_out(by: members(:anna), seen: notice.sending_mark)
      @jordi.stop_family_messages
      GuestNotice::Batch.unfinished.each(&:carry_out)
    end

    assert_equal %w[merce@example.com], mails.flat_map(&:to)
    assert_equal({"sent" => 1, "skipped" => 1}, notice.deliveries.group(:state).count)
  end

  test "the details are prepared two weeks before, once, and wait for a member" do
    travel_to @session.starts_at - 15.days
    remind
    assert_empty @session.guest_notices

    travel_to @session.starts_at - 14.days
    2.times { remind }
    notice = @session.guest_notices.details.sole
    assert_equal ["Aprova els detalls per a les famílies: El cos i els castells"], notice.tasks.undone.map(&:name)
    assert_empty mails

    notice.dismiss by: members(:anna)
    remind
    assert_equal [notice], @session.guest_notices.details.to_a
  end

  test "details that a member began and left get a task, and go away when the session begins" do
    notice = GuestNotice.waiting_for(@session, "details")
    assert_equal [notice, 0], [GuestNotice.waiting_for(@session, "details"), notice.tasks.count]
    remind
    assert_equal 1, notice.tasks.undone.count

    travel_to @session.starts_at + 1.minute
    assert_equal [:late], notice.reload.obstacles
    remind
    assert_not GuestNotice.exists?(notice.id)
  end

  test "nothing leaves that is not on the site in the language of each one" do
    details, calendar = GuestNotice.waiting_for(@session, "details"), GuestNotice.waiting_for(@term, "calendar")
    for_everybody do
      assert_equal [[], []], [details, calendar].map(&:obstacles)
      another_session("Només en català", nil, at: Time.zone.local(2027, 2, 14, 10))
      assert_equal [[], [:no_page_ja]], again(details, calendar).map(&:obstacles)
      @session.update! hidden_at: Time.current
      assert_equal [[:no_page], [:no_page_ja]], again(details, calendar).map(&:obstacles)
      @session.update! hidden_at: nil, phase: "save_the_date"
      assert_equal [:no_page], again(details).sole.obstacles
      @term.sessions.each { it.update! cancelled_at: Time.current }
      assert_equal [[:cancelled], [:no_sessions]], again(GuestNotice.waiting_for(@session.reload, "details"), calendar).map { it.obstacles.first(1) }
    end
  end

  test "a price or a session that changes after the member read it has to be read again" do
    notice = GuestNotice.waiting_for(@term, "calendar")
    for_everybody do
      seen = notice.sending_mark
      @session.rates.first.update! price: 2_000
      assert_not again(notice).sole.send_out(by: members(:anna), seen:)
      seen = again(notice).sole.sending_mark
      another_session("Els gegants", "巨人", at: Time.zone.local(2027, 2, 14, 10))
      assert_not again(notice).sole.send_out(by: members(:anna), seen:)
      seen = again(notice).sole.sending_mark
      @session.rates.first.then { |rate| rate.update_columns category: (Rate::AGE_BANDS - @session.rates.map(&:category)).first }
      assert_not_equal seen, again(notice).sole.sending_mark
      seen = again(notice).sole.sending_mark
      @session.update! sign_up_closes_at: @session.starts_at - 2.days
      assert_not_equal seen, again(notice).sole.sending_mark
    end
  end

  test "two adults that become one contact keep what each was sent, and neither gets more when one had stopped" do
    send_to_families GuestNotice.waiting_for(@term, "calendar")
    @jordi.stop_family_messages
    merce = Contact.find(contacts(:merce).id)
    Contact::Merge.new(merce, @jordi).call

    assert_equal 2, merce.guest_notice_deliveries.count
    assert_empty Contact.hearing_of_patufets
  end

  test "a complaint stops these mails, and an address that does not exist or another report does not" do
    Contact::FamilyMessages.hear("RecordType" => "Bounce", "Type" => "HardBounce", "Email" => "merce@example.com")
    assert_nil contacts(:merce).reload.family_messages_stopped_at
    2.times { Contact::FamilyMessages.hear("RecordType" => "SpamComplaint", "Type" => "SpamComplaint", "Email" => "merce@example.com") }
    assert contacts(:merce).reload.family_messages_stopped_at
    Contact::FamilyMessages.hear("RecordType" => "SpamComplaint", "Type" => "SpamComplaint", "Email" => "nobody@example.com")
  end

  private

  def send_to_families(notice)
    for_everybody do
      notice = GuestNotice.find(notice.id)
      assert notice.send_out(by: members(:anna), seen: notice.sending_mark), notice.obstacles.inspect
      GuestNotice::Batch.unfinished.each(&:carry_out)
    end
  end

  def again(*notices) = notices.map { GuestNotice.find(it.id) }
  def mail_to(name) = mails.find { it.to == ["#{name}@example.com"] }
  def move = Activity.find(@session.id).then { it.update! starts_at: it.starts_at - 15.minutes }
  def remind = GuestRemindersJob.perform_now

  def translate(session, title)
    session.save_draft "ja", seen: session.newest_edition("ja")&.mark, by: members(:anna), title:, blocks: [{kind: "text", body: "<p>#{title}</p>"}]
    assert session.reload.newest_edition("ja").publish(by: members(:anna))
    session.reload
  end

  def another_session(title, japanese, at:)
    session = Term::NewSession.new(term: @term, title:, starts_at: at, ends_at: at + 2.hours, price: 1_500)
    assert session.save(by: members(:anna)), session.errors.full_messages.to_s
    session = session.activity.reload
    session.save_draft "ca", seen: session.newest_edition("ca").mark, by: members(:anna), title:, blocks: [{kind: "text", body: "<p>Hola</p>"}]
    assert session.reload.enter("details", by: members(:anna)), session.errors.full_messages.to_s
    translate session, japanese if japanese
    session
  end
end
