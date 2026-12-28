require "test_helper"
require "support/sample_announcements"

class AnnouncementsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include SampleAnnouncements

  setup { sign_in @anna = members(:anna) }

  test "the conversation shows the proposal and leads to it, and the proposal leads back" do
    announcement = requested
    get gestio_conversation_path(announcement.conversation)
    assert_select "#announcement p", "Per aprovar"
    editor = css_select("#announcement a").sole["href"]
    get editor
    assert_response :success
    assert_select "#approval a[href='#{gestio_conversation_path(announcement.conversation)}']"

    get gestio_conversation_path(conversations(:question))
    assert_select "#announcement", 0
  end

  test "the editor shows the whole link, says what is missing, and lets nobody publish one language alone" do
    link = "https://example.com/#{"fira/" * 40}"
    announcement = requested(link:)
    open_editor announcement
    assert_select "#approval-state dd", link
    assert_select "#approval-state li", "Falta el text en japonès. Escriu-lo o demana la traducció a l'assistent."
    assert_select "[formaction*=publicacio]", 0

    patch gestio_announcement_text_publication_path(announcement, "ca"), params: {seen: announcement.newest_edition("ca").mark, title: "Fira", blocks: {}}
    assert_response :unprocessable_content
    assert_select "turbo-stream p", /l'anunci no està aprovat/
    approve announcement
    assert_equal "No s'ha aprovat. A sota diu què falta.", flash[:alert]
    assert_empty announcement.reload.live_editions
  end

  test "once both are there it is approved, shows on the page, and nothing is sent to anybody" do
    announcement = with_both
    open_editor announcement
    assert_select "#approval-state li", 0
    assert_no_difference(-> { Message.count }) { perform_enqueued_jobs { approve announcement } }
    follow_redirect!
    assert_select "[role=status]", /respon-li des de la conversa/
    assert_select "#approval h2", /\AAprovat, fins al/
    assert_select "#approval a[href='/comunitat']"
    assert_predicate announcement.conversation.reload, :waiting?
    assert_empty ActionMailer::Base.deliveries

    get "/ja/comunitat"
    assert_select "main li h2", "ブックフェア"
  end

  test "an announcement that changed meanwhile is read again before it is approved" do
    announcement = with_both
    open_editor announcement
    seen = css_select("input[name='seen[]'][form=approve]").pluck("value")
    assert_equal announcement.mark, seen
    announcement.update! link: "https://example.org"
    approve(announcement, seen:)
    assert_match(/ha canviat mentre el miraves/, flash[:alert])
    assert_not_predicate announcement.reload, :approved?
  end

  test "saving a text or the settings also changes what the approval says" do
    announcement = requested(ends_on: nil)
    patch gestio_announcement_text_path(announcement, "ja"), params: {seen: "", title: "ブックフェア", blocks: {Block.new_id => {kind: "text", body: "<p>来てください。</p>"}}}, as: :turbo_stream
    assert_select "turbo-stream[target=approval-state] li", text: /Falta l'últim dia/
    assert_select "turbo-stream[target=approval-state] li", {text: /Falta el text en japonès/, count: 0}
    japanese = Announcement.find(announcement.id).mark.last
    assert_select "turbo-stream[target=seen-ja] input[value='#{japanese}']"
    assert_select "turbo-stream[target=seen-ca], turbo-stream[target=seen-settings]", 0

    open_editor announcement
    frame = {"Turbo-Frame" => "settings"}
    patch gestio_announcement_path(announcement), params: {settings_read: css_select("input[name=settings_read]").sole["value"], text_language: "ca", record: {organization: "Llibreters", link: "", ends_on: 3.days.from_now.to_date}}, headers: frame
    get response.location, headers: frame
    assert_select "turbo-frame#settings turbo-stream[target=approval-state]"
    assert_select "turbo-frame#settings turbo-stream[target=seen-settings] input[value='#{Announcement.find(announcement.id).mark.first}']"
    assert_select "turbo-stream[target=seen-ca], turbo-stream[target=seen-ja]", 0
  end

  test "a new last day shows or takes away the link to the page" do
    announcement = approved
    {Date.yesterday => 0, Date.tomorrow => 1}.each do |day, links|
      open_editor announcement
      frame = {"Turbo-Frame" => "settings"}
      patch gestio_announcement_path(announcement), params: {settings_read: css_select("input[name=settings_read]").sole["value"], text_language: "ca", record: {organization: "Llibreters", link: "", ends_on: day}}, headers: frame
      get response.location, headers: frame
      assert_select "turbo-stream[target=approval-state] h2"
      assert_select "turbo-stream[target=approval-state] a[href='/comunitat']", links
    end
  end

  test "settings that cannot be are said next to their field" do
    announcement = approved
    open_editor announcement
    patch gestio_announcement_path(announcement), params: {settings_read: css_select("input[name=settings_read]").sole["value"], text_language: "ca", record: {organization: "", link: "javascript:alert(1)", ends_on: ""}}
    assert_response :unprocessable_content
    %w[organization link ends-on].each { assert_select "##{it}-errors [role=alert]" }
    assert_includes Announcement.shown_in("ca"), announcement
  end

  test "an approved one can be corrected, but not be left in one language" do
    announcement = approved
    open_editor announcement
    assert_select "#text-ca"
    assert_select "[id^=withdraw-]", 0
    delete gestio_announcement_text_publication_path(announcement, "ja"), params: {live: announcement.live_edition("ja").mark}
    assert_match(/en els dos idiomes/, flash[:alert])

    patch gestio_announcement_text_publication_path(announcement, "ca"), params: {seen: announcement.newest_edition("ca").mark, title: "Fira gran", blocks: {Block.new_id => {kind: "text", body: "<p>Vine.</p>"}}}
    assert_match(/A la pàgina de la comunitat es veurà/, flash[:notice])
    get announcements_path
    assert_select "main li h2", "Fira gran"
  end

  test "it is taken off the page, and deleted" do
    announcement = approved
    delete gestio_announcement_approval_path(announcement, text_language: "ca")
    get announcements_path
    assert_select "main li h2", {text: "Fira del llibre", count: 0}
    get gestio_announcement_text_path(announcement, "ca")
    assert_select "#approval h2", "Per aprovar"
    assert_select "#states-ca", "Text a punt"

    delete gestio_announcement_path(announcement)
    assert_redirected_to gestio_announcements_path
    assert Conversation.exists?(announcement.conversation_id)
  end

  test "the list has first those that wait, and each says how it is" do
    ended = approved(title: "Acabada", ends_on: Date.current)
    waiting = requested(title: "Nova")
    travel 1.day
    sign_in @anna
    get gestio_announcements_path
    assert_equal ["Nova", "Acabada", "Concert de Nadal"], css_select("li h2").map(&:text)
    assert_select "#announcement_#{waiting.id} p", "Llibreters Inventats · Per aprovar"
    assert_select "#announcement_#{ended.id} p", /Acabat: l'últim dia era/
  end

  test "a member begins one without any request" do
    post gestio_announcements_path, params: {edition: {title: "Festa del barri", language: "ca"}, record: {organization: ""}}
    assert_response :unprocessable_content
    assert_select "#organization-errors [role=alert]"

    post gestio_announcements_path, params: {edition: {title: "Festa del barri", language: "ca"}, record: {organization: "Veïns Inventats"}}
    announcement = Announcement.find_by!(organization: "Veïns Inventats")
    assert_redirected_to gestio_announcement_text_path(announcement, "ca")
    assert_equal %i[not_valid_ca no_text_ja no_last_day], announcement.obstacles
  end

  {community_page: "Pàgina de la comunitat", public_site: "Web pública"}.each do |part, name|
    test "while #{part} is off it says when an approved one will be seen" do
      parts(part).switch_off
      announcement = with_both
      open_editor announcement
      approve announcement
      follow_redirect!
      assert_select "[role=status]", /quan s'encengui/
      assert_select "#approval p", "La part «#{name}» està apagada: l'anunci es veurà quan s'encengui."
      assert_select "#approval a[href='/comunitat']", 0
    end
  end

  test "whoever is not of the board can neither see nor approve it" do
    announcement = with_both
    sign_in identities(:carla)
    get gestio_announcement_text_path(announcement, "ca")
    assert_response :not_found
    approve announcement
    assert_response :not_found
    assert_not_predicate announcement.reload, :approved?
  end

  test "an issue keeps showing the announcement that was chosen, and says why it is not in the mail" do
    issue = newsletter_issues(:autumn)
    issue.save_draft "ca", seen: issue.newest_edition("ca").mark, by: @anna, title: "Butlletí", blocks: [{kind: "announcement_card", announcement_id: announcements(:concert).id}]
    announcements(:concert).take_off
    get gestio_newsletter_issue_text_path(issue, "ca")
    assert_select "section[data-kind=announcement_card]" do
      assert_select "option[selected]", "Concert de Nadal · Cor Inventat"
      assert_select "p", "Al correu no hi surt. L'anunci no està aprovat."
    end
  end

  test "the issue offers what is on the page, and nothing else" do
    requested title: "Per aprovar"
    approved title: "Acabada", ends_on: Date.current
    approved title: "Fira"
    travel 1.day
    sign_in @anna
    get new_gestio_newsletter_issue_text_block_path(newsletter_issues(:autumn), "ca", kind: "announcement_card")
    assert_equal ["Tria un anunci", "Fira · Llibreters Inventats", "Concert de Nadal · Cor Inventat"], css_select("option").map(&:text)
  end

  private

  def open_editor(announcement) = get(gestio_announcement_text_path(announcement, "ca"))

  def approve(announcement, seen: announcement.mark) = post(gestio_announcement_approval_path(announcement, text_language: "ca"), params: {seen:})
end
