require "test_helper"
require "support/forgery_protection"
require "support/newsletter_readers"
require "support/patufets"

class FamilyMessagesTest < ActionDispatch::IntegrationTest
  include ForgeryProtection
  include NewsletterReaders
  include Patufets

  setup do
    two_weeks_before_the_session
    @term = @session.term
    contacts(:jordi).update! language: "ca"
  end

  test "a member prepares the calendar of a term, copies it for the group of the families and sends it" do
    sign_in members(:anna)
    get gestio_term_path(@term)
    for_everybody do
      submit "form[action='#{gestio_term_calendar_notice_path(@term)}']"
      assert_select "h1", "Calendari per a les famílies"
      assert_select "#families textarea[lang=ca]", /Calendari|Tardor 2126.*El cos i els castells.*patufets\/programacio\z/m
      assert_select "#families textarea[lang=ja]", %r{2126年秋.*/ja/patufets/programacio\z}m
      assert_select "#mail", 0
      submit "form[action='#{gestio_guest_notice_sending_path(GuestNotice.calendar.sole)}']"
      assert_select "[role=status]", /S'està enviant a 2 persones/
    end
    assert_equal "/gestio/avisos/#{GuestNotice.calendar.sole.id}", path
    get gestio_term_path(@term)
    assert_select "#calendar li", /Calendari per a les famílies: Enviat el .* per Anna/

    contacts(:jordi).destroy
    get gestio_guest_notice_path(GuestNotice.calendar.sole)
    assert_response :success
  end

  test "what a member writes shows in the text to paste as it was written" do
    sign_in members(:anna)
    get gestio_activity_guest_notices_path(@session)
    submit "form[action='#{gestio_activity_details_notice_path(@session)}']"
    notice = @session.guest_notices.details.sole
    submit "form[action='#{gestio_guest_notice_path(notice)}'].flex", guest_notice: {body_ca: "Porteu <aigua> & fruita", body_ja: "水筒"}

    assert_includes css_select("#families textarea[lang=ca]").sole.text, "Porteu <aigua> & fruita"
    assert_no_match(/Pau|Laia|Mercè|secret=/, css_select("#families").text)
    delete gestio_guest_notice_path(notice)
    assert_redirected_to gestio_activity_guest_notices_path(@session)
  end

  test "a session that is cancelled gives the money back and offers a text to paste" do
    send_calendar
    booking = session_confirmed @pau
    assert booking.money_came(way: "cash", received_at: Date.current, seen: booking.total, by: members(:anna))
    @session.reload.cancel by: members(:anna)
    sign_in members(:anna)
    get gestio_guest_notice_path(@session.guest_notices.cancellation.sole)

    assert_select "#families textarea[lang=ca]", /Hem hagut de cancel·lar aquesta sessió/
    assert_select "#mail", /Et tornarem tot el que has pagat/
    refunds = Activity::RefundList.new(@session)
    assert refunds.confirm(by: members(:anna), seen: refunds.mark)
    assert_equal [1_500, "by_hand"], Refund.sole.then { [it.amount, it.status] }
  end

  test "an activity that is no session of the Patufets has neither details nor a list for a teacher" do
    sign_in members(:anna)
    chestnuts = activities(:chestnuts)
    get gestio_activity_guest_notices_path(chestnuts)
    assert_select "#write"
    assert_select "#details", 0
    get gestio_activity_guest_list_path(chestnuts)
    assert_select "#export"
    assert_select "#sheet", 0
    [gestio_activity_details_notice_path(chestnuts), gestio_activity_sheet_links_path(chestnuts, person: "Dolors")].each do |address|
      post address
      assert_response :not_found
    end
  end

  test "somebody stops the mails from the link in one of them, which only shows the button until it is pressed, and begins again" do
    send_calendar
    address = URI(mails.find { it.to == ["merce@example.com"] }.header["List-Unsubscribe"].value[/<(.+)>/, 1]).request_uri
    get address
    assert_select "p", /Reps el calendari/
    assert_nil contacts(:merce).reload.family_messages_stopped_at

    protect_from_forgery { post address, params: {"List-Unsubscribe" => "One-Click"} }
    assert_response :success
    assert contacts(:merce).reload.family_messages_stopped_at
    assert_nil contacts(:jordi).reload.family_messages_stopped_at
    sign_in members(:anna)
    get gestio_contact_path(contacts(:merce))
    assert_select "main", /No vol els correus dels Patufets des del 10 de gener de 2027/

    delete address
    follow_redirect!
    assert_select "p", /Reps el calendari/
    assert_nil contacts(:merce).reload.family_messages_stopped_at
  end

  test "a link that was cut stops nobody" do
    ["/patufets/correus", "/ja/patufets/correus?secret=x"].each do |address|
      get address
      assert_response :success
      assert_select "form[action*=correus]", 0
      post address
      assert_response :not_found
      delete address
      assert_response :see_other
    end
    assert_equal 2, Contact.hearing_of_patufets.count
  end

  test "the page of the family leads to its mails" do
    sign_in identities(:jordi)
    get family_path
    get css_select("a[href*='patufets/correus']").sole["href"]
    assert_select "form[action*=correus] button", "No els vull rebre"
  end

  private

  def send_calendar
    for_everybody do
      notice = GuestNotice.waiting_for(@term, "calendar")
      assert notice.send_out(by: members(:anna), seen: notice.sending_mark), notice.obstacles.inspect
      GuestNotice::Batch.unfinished.each(&:carry_out)
    end
  end

  # As a browser does, with the hidden fields of the form.
  def submit(form, **)
    form = css_select(form).first
    hidden = form.css("input[type=hidden]").to_h { [it["name"], it["value"]] }
    process hidden["_method"]&.to_sym || :post, form["action"], params: {**hidden.except("_method"), **}
    follow_redirect!
  end
end
