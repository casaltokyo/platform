require "test_helper"
require "support/newsletter_readers"
require "support/sample_bookings"

class GuestNoticeTest < ActiveSupport::TestCase
  include NewsletterReaders
  include SampleBookings

  setup do
    LegalText.write_missing
    @anna = members(:anna)
    @activity = activities(:chestnuts)
  end

  test "another meeting place prepares a notice, which leaves once it is approved, in the language of each one" do
    catalan, japanese = confirmed(email_address: "nora@example.com"), confirmed(email_address: "hanako@example.com", language: "ja")
    move_meeting_point
    notice = @activity.guest_notices.sole
    assert_equal ["change", "Aprova l'avís de canvi: Castanyada", false], [notice.kind, notice.tasks.sole.name, notice.tasks.sole.done?]
    work
    assert_empty notices_sent

    assert send_out(notice)
    work
    to_nora, to_hanako = %w[nora@example.com hanako@example.com].map { |address| notices_sent.find { it.to == [address] } }
    {to_nora => ["tornarem tot el que has pagat", "A la sortida sud.", "Abans: A la sortida nord.", catalan], to_hanako => ["全額返金します", "南口の改札前。", "変更前：北口の改札前。", japanese]}.each do |mail, (*words, booking)|
      [mail.text_part, mail.html_part].each { |part| words.each { assert_includes part.decoded, it } }
      assert_equal booking, Booking.from_link(CGI.unescape(mail.text_part.decoded[/secret=(\S+)/, 1]))
    end
    assert_equal ["Canvi de dia, hora o lloc: Castanyada", "日時・場所変更のお知らせ：焼き栗の会"], [to_nora.subject, to_hanako.subject]
    assert_equal ["outbound"], notices_sent.map(&:message_stream).uniq
    assert_equal [@anna, true], [notice.reload.sent_by, notice.tasks.sole.done?]
    assert catalan.reload.moved?
  end

  test "the day, the hour or the place that changes once more is in the same notice, and going back leaves none" do
    confirmed
    first = @activity.starts_at
    @activity.update! starts_at: first + 1.hour
    @activity.update! starts_at: first + 2.hours
    notice = @activity.guest_notices.sole
    assert_equal [first, 1], [notice.before.starts_at, Task.undone.where(kind: GuestNotice::TASK).count]

    @activity.update! starts_at: first
    assert_empty @activity.guest_notices.reload
    assert_empty Task.where(kind: GuestNotice::TASK)
  end

  test "what a member read is what leaves: another change since then has to be read again" do
    confirmed
    @activity.update! starts_at: @activity.starts_at + 1.hour
    notice = @activity.guest_notices.sole
    seen = notice.sending_mark
    @activity.update! starts_at: @activity.starts_at + 1.hour

    assert_not GuestNotice.find(notice.id).send_out(by: @anna, seen:)
    assert send_out(notice)
    assert_not GuestNotice.find(notice.id).send_out(by: @anna, seen: notice.sending_mark)
    assert_equal 1, notice.deliveries.count
  end

  test "a change after the approval stops what has not left, and prepares another notice" do
    confirmed
    @activity.update! starts_at: @activity.starts_at + 1.hour
    old = @activity.guest_notices.sole
    send_out old
    @activity.update! starts_at: @activity.starts_at + 1.hour
    work

    assert_empty notices_sent
    assert_equal %w[skipped], old.deliveries.map(&:state)
    assert_equal old.before.starts_at, @activity.guest_notices.undecided.change.sole.before.starts_at
  end

  test "whoever signed up between a change and its undoing is told, and nobody else" do
    confirmed
    first = @activity.starts_at
    @activity.update! starts_at: first + 1.hour
    travel 1.minute
    between = confirmed
    travel 1.minute
    @activity.update! starts_at: first
    notice = @activity.guest_notices.reload.sole
    assert_equal [[between], first + 1.hour], [notice.recipients.to_a, notice.before.starts_at]

    travel 1.minute
    @activity.update! starts_at: first + 2.hours
    assert_equal [2, first], notice.reload.then { [it.recipients.count, it.before.starts_at] }
  end

  test "a change is still told when the activity is cancelled and taken up again, whichever came first" do
    confirmed
    first = @activity.starts_at
    @activity.update! starts_at: first + 1.hour
    @activity.cancel by: @anna
    assert_equal ["Aprova l'avís de cancel·lació: Castanyada"], waiting_tasks
    assert_not send_out(@activity.guest_notices.change.sole)
    @activity.take_up_again
    assert_equal ["Aprova l'avís de canvi: Castanyada"], waiting_tasks

    @activity.guest_notices.reload.sole.destroy!
    @activity.cancel by: @anna
    @activity.update! starts_at: first + 2.hours
    assert_equal 1, waiting_tasks.size
    @activity.take_up_again
    assert_equal first + 1.hour, @activity.guest_notices.reload.sole.before.starts_at
    assert_equal ["Aprova l'avís de canvi: Castanyada"], waiting_tasks
  end

  test "an approved change that reached nobody is told with the next one, or when the activity is taken up again" do
    confirmed
    first = @activity.starts_at
    @activity.update! starts_at: first + 1.hour
    send_out @activity.guest_notices.sole
    @activity.cancel by: @anna
    work
    @activity.take_up_again
    notice = @activity.guest_notices.undecided.sole
    assert_equal ["change", first], [notice.kind, notice.before.starts_at]

    send_out notice
    work
    assert_equal 1, notices_sent.size
    @activity.update! starts_at: first + 2.hours
    assert_equal first + 1.hour, @activity.guest_notices.undecided.sole.before.starts_at
  end

  test "the mail says the new time and place, and those of before" do
    confirmed
    confirmed language: "ja"
    @activity.update! starts_at: @activity.starts_at + 1.hour
    venues(:hall).update! address: "〒000-0000 東京都見本区例町9-9-9"
    notice = @activity.guest_notices.sole
    send_out notice
    work
    before = notice.before
    assert_equal 2, notices_sent.size
    notices_sent.each do |mail|
      [mail.text_part, mail.html_part].each do |part|
        [@activity.starts_at, before.starts_at].each { |time| assert_includes part.decoded, time.strftime("%H:%M") }
        %w[例町9-9-9 例町1-2-3].each { assert_includes part.decoded, it }
        assert_match(/Abans:|変更前：/, part.decoded)
      end
    end
  end

  test "a cancellation that was approved does not leave once the activity is taken up again" do
    confirmed
    @activity.cancel by: @anna
    notice = @activity.guest_notices.sole
    send_out notice
    @activity.take_up_again
    work
    assert_empty notices_sent
    assert_equal %w[skipped], notice.deliveries.map(&:state)
  end

  test "a cancellation is also for whoever was offered a place, and not for whoever had given it up" do
    @activity.update! places: 1
    gone = confirmed
    offered = waiting
    gone.cancel
    assert offered.reload.offered?
    travel 1.minute
    @activity.cancel by: @anna
    assert_equal [offered], @activity.guest_notices.sole.recipients.to_a
  end

  test "what stopped and is tried again when the activity has begun does not leave" do
    confirmed
    travel_to @activity.starts_at - 2.days
    remind
    notice = @activity.guest_notices.sole
    for_everybody { assert send_out(notice) }
    work
    travel_to @activity.starts_at + 1.minute
    notice.batches.sole.try_again
    for_everybody { work }
    assert_empty notices_sent
    assert_equal %w[skipped], notice.deliveries.map(&:state)
  end

  test "a change of what is over cannot be sent, and goes away" do
    confirmed
    @activity.update! starts_at: @activity.starts_at + 1.hour
    notice = @activity.guest_notices.sole
    travel_to @activity.ends_at + 1.minute
    assert_includes GuestNotice.find(notice.id).obstacles, :late
    remind
    assert_empty @activity.guest_notices.reload
    venues(:hall).update! address: "〒000-0000 東京都見本区例町9-9-9"
    assert_empty @activity.guest_notices.reload
  end

  test "a change is not told to whoever signed up after it, and is prepared for nobody when nobody comes" do
    @activity.update! starts_at: @activity.starts_at + 1.hour
    assert_empty @activity.guest_notices
    before = confirmed
    travel 1.minute
    @activity.update! starts_at: @activity.starts_at + 1.hour
    travel 1.minute
    confirmed
    assert_equal [before], @activity.guest_notices.sole.recipients.to_a
  end

  test "another name of the place is no change, and another address is one, also for the money" do
    booking = confirmed
    venues(:hall).update! name_ca: "Sala Gran del Parc"
    assert_empty @activity.guest_notices
    assert_not booking.reload.moved?
    venues(:hall).update! address: "〒000-0000 東京都見本区例町9-9-9"
    assert_equal "〒000-0000 東京都見本区例町1-2-3", @activity.guest_notices.sole.before.address
    assert booking.reload.moved?
  end

  test "whoever left the newsletter still gets the notice" do
    booking = confirmed
    read booking.contact, "activities"
    booking.contact.leave_newsletter because: :asked
    message = write("Porteu abric.", "上着をお持ちください。")
    assert send_out(message)
    work
    assert_equal [[[booking.email_address], "outbound"]], notices_sent.map { [it.to, it.message_stream] }
    assert_includes notices_sent.sole.html_part.decoded, "Porteu abric."
  end

  test "a cancellation is for those who come and those who wait, and only whoever paid reads that the money goes back" do
    paid, owing = confirmed(adults: 2), confirmed
    paid.money_came way: "cash", received_at: Date.current, seen: paid.total, by: @anna
    @activity.update! places: 3
    in_line = waiting
    @activity.update! starts_at: @activity.starts_at + 1.hour
    assert @activity.cancel(by: @anna)

    notice = @activity.guest_notices.cancellation.sole
    assert send_out(notice)
    work
    said = notices_sent.to_h { [it.to.sole, it.text_part.decoded.include?("Et tornarem tot el que has pagat")] }
    assert_equal({paid.email_address => true, owing.email_address => false, in_line.email_address => false}, said)
  end

  test "an activity that is taken up again leaves no notice that it is cancelled" do
    confirmed
    @activity.cancel by: @anna
    assert_equal %w[cancellation], @activity.guest_notices.map(&:kind)
    @activity.take_up_again
    assert_empty @activity.guest_notices.reload
  end

  test "the reminder is prepared three days before, once, and the board is asked again the day before" do
    booking = confirmed
    travel_to @activity.starts_at - 4.days
    remind
    assert_empty @activity.guest_notices
    travel_to @activity.starts_at - 3.days
    2.times { remind }
    task = @activity.guest_notices.sole.tasks.sole
    assert_equal [Date.current, false], [task.due_on, Task.due_and_untold.include?(task)]

    travel_to @activity.starts_at - 1.day
    remind
    notice = @activity.guest_notices.sole
    assert send_out(notice)
    work
    ["L'activitat és d'aquí a pocs dies", "Sala del Parc", "A la sortida nord.", "3.000"].each { assert_includes notices_sent.sole.text_part.decoded, it }
    assert_equal [booking.email_address], notices_sent.sole.to
    remind
    assert_equal 1, @activity.guest_notices.count
  end

  test "the board hears once of a notice that waits, and again the day before, also when the day has moved" do
    confirmed
    @activity.update! starts_at: @activity.starts_at + 1.hour
    @activity.update! starts_at: @activity.starts_at + 2.hours
    notice = @activity.guest_notices.sole
    told = notice.board_notices.order(:due_at)
    assert_equal ["guest_notice", "guest_notice_tomorrow"], told.map(&:kind)
    assert_equal @activity.starts_at - 1.day, told.last.due_at
    assert notice.waiting?
    send_out notice
    assert_not notice.reload.waiting?

    travel_to @activity.starts_at - 2.hours
    @activity.cancel by: @anna
    assert_equal ["guest_notice"], @activity.guest_notices.cancellation.sole.board_notices.map(&:kind)
  end

  test "a reminder that nobody approved goes away when the activity begins, and one that is put off gets another" do
    confirmed
    travel_to @activity.starts_at - 2.days
    remind
    assert send_out(@activity.guest_notices.sole)
    @activity.update! starts_at: @activity.starts_at + 20.days, ends_at: @activity.ends_at + 20.days
    travel_to @activity.starts_at - 2.days
    remind
    assert_equal 2, @activity.guest_notices.reminder.count
    travel_to @activity.starts_at + 1.minute
    remind
    assert_empty @activity.guest_notices.reminder.undecided
  end

  test "words in one language alone do not leave for those who read the other" do
    confirmed
    message = write("Porteu abric.", nil)
    assert_empty message.obstacles
    confirmed language: "ja"
    assert_equal [:no_text_ja], GuestNotice.find(message.id).obstacles
    assert_not send_out(message)
    assert_not GuestNotice.new(activity: @activity, kind: "message").valid?
  end

  test "a guest without an address is named for the member, and the others get it" do
    confirmed
    @activity.bookings.create!(name: "Sense Correu", language: "ca", phone: "090-0000-0000", state: "confirmed", confirmed_at: Time.current, contact: contacts(:roger))
    message = write("Hola", "こんにちは。")
    assert_equal [["Sense Correu"], 1], [message.without_address.map(&:name), message.reached_now.size]
  end

  test "it leaves for the board alone while mail does not leave for everybody" do
    confirmed email_address: "nora@example.org"
    message = write("Hola", "こんにちは。")
    assert_equal [:nobody], message.obstacles
    for_everybody { assert_empty message.obstacles }
  end

  test "mail that is turned off after the approval stops it, and nobody loses it" do
    confirmed
    message = write("Hola", "こんにちは。")
    for_everybody { assert send_out(message) }
    work
    assert_equal ["failed", %w[waiting]], [message.batches.sole.state, message.deliveries.map(&:state)]
    assert_empty notices_sent
    message.batches.sole.try_again
    for_everybody { work }
    assert_equal 1, notices_sent.size
  end

  test "an answer of Postmark that was lost is looked up, and nobody gets it twice" do
    confirmed
    message = write("Hola", "こんにちは。")
    send_out message
    Fake::PostmarkGateway.loses_answers = true
    work
    assert_equal %w[waiting], message.deliveries.map(&:state)
    travel 20.minutes
    message.batches.sole.carry_out
    assert_equal [1, %w[sent]], [notices_sent.size, message.deliveries.reload.map(&:state)]
  end

  test "whoever cancels before it leaves gets nothing" do
    booking = confirmed
    message = write("Hola", "こんにちは。")
    send_out message
    booking.cancel
    work
    assert_empty notices_sent
    assert_equal %w[skipped], message.deliveries.map(&:state)
  end

  test "a task that is done without sending it means that it does not have to be sent, and can be taken back" do
    confirmed
    move_meeting_point
    notice = @activity.guest_notices.sole
    assert notice.dismiss(by: @anna)
    task = notice.tasks.sole
    assert_equal [true, true, [:decided]], [notice.reload.dismissed?, task.done?, notice.obstacles]
    assert task.take_back
    assert_not notice.reload.decided?

    notice.dismiss by: @anna
    @activity.update! starts_at: @activity.starts_at + 1.hour
    assert_not task.reload.take_back
    @activity.guest_notices.undecided.sole.destroy!
    assert task.take_back

    send_out notice
    assert_not task.reload.take_back
    assert_not notice.reload.dismissed?
  end

  test "what was decided does not change any more" do
    confirmed
    message = write("Hola", "こんにちは。")
    send_out message
    assert_not GuestNotice.find(message.id).update(body_ca: "Una altra cosa")
  end

  private

  def move_meeting_point = venues(:hall).update!(meeting_point_ca: "A la sortida sud.", meeting_point_ja: "南口の改札前。")

  def write(body_ca, body_ja) = GuestNotice.create!(activity: @activity, kind: "message", body_ca:, body_ja:)

  # As another request would, with nothing read before.
  def send_out(notice) = GuestNotice.find(notice.id).then { it.send_out(by: @anna, seen: it.sending_mark) }

  def waiting_tasks = Task.undone.where(kind: GuestNotice::TASK).map(&:name)
  def remind = GuestRemindersJob.perform_now
  def work = GuestNotice::Batch.unfinished.each(&:carry_out)
  def notices_sent = mails.select { it.metadata.key? "delivery" }
end
