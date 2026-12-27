require "test_helper"
require "support/query_count"
require "support/sample_conversations"

class InboxTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper
  include QueryCount
  include SampleConversations

  setup do
    @anna, @bernat = members(:anna, :bernat)
    Conversation.destroy_all
    sign_in @anna
  end

  test "the first screen says what waits for me, what is nobody's and what is late" do
    travel_to Time.zone.parse("2027-01-08 10:00")
    late, mine_late = conversation("Tard"), conversation("Meva i tard")
    late.assign @bernat
    mine_late.assign @anna
    travel_to Time.zone.parse("2027-01-19 10:00")
    mine, unassigned, other, done = %w[Meva Ningú Altra Feta].map { conversation it }
    mine.assign @anna
    other.assign @bernat
    done.settle "no_answer", by: @anna, seen: done.mark

    sign_in @anna
    get gestio_conversations_path
    assert_equal({"mine" => ["Meva i tard", "Meva"], "unassigned" => %w[Ningú], "late" => %w[Tard], "others" => %w[Altra], "settled" => %w[Feta]},
      css_select("main section").to_h { |section| [section["id"], section.css("li p.line-clamp-2").map(&:text)] })
    assert_select "#mine h2", "Et toquen a tu (2)"
    assert_select "#mine li", text: /Fa tard/, count: 1
    assert_select "#late li", /Bernat Prova/
    assert_select "#unassigned a[href='#{gestio_conversation_path(unassigned)}']"
  end

  test "the board chooses the turns, and the inbox says who is on duty" do
    travel_to Time.zone.parse("2027-01-15 10:00")
    sign_in @anna
    get gestio_conversations_path
    assert_select "main", /no hi ha ningú de guàrdia/

    get gestio_duty_rota_path
    assert_select "ol li:first-child label", /desembre de 2026 i gener de 2027.*ara/m
    seen = css_select("input[name=seen]").first["value"]
    patch gestio_duty_rota_path, params: {seen:, members: {"2026-12-01" => @bernat.id, "2027-02-01" => @anna.id, "2027-04-01" => ""}}
    follow_redirect!
    assert_select "[role=status]", "Torns desats."
    assert_equal %w[Bernat Anna] * 3, css_select("ol option[selected]").map { it.text.split.first }

    patch gestio_duty_rota_path, params: {seen:, members: {"2026-12-01" => @anna.id}}
    assert_response :conflict
    assert_select "ol li:first-child option[selected]", "Anna Prova"
    get gestio_conversations_path
    assert_select "main", /De guàrdia: Bernat Prova, fins al 31/
  end

  test "an empty inbox says so" do
    get gestio_conversations_path
    assert_select "#mine p", "No tens cap missatge pendent."
    assert_select "#unassigned p", "Tots els missatges tenen responsable."
    assert_select "main section", 2
  end

  test "a longer list asks nothing more of the database" do
    conversation
    get gestio_conversations_path
    one = queries { get gestio_conversations_path }
    3.times { conversation }
    assert_equal one, queries { get gestio_conversations_path }
  end

  test "a member answers, and the page says when it left" do
    open_one
    assert_select "h1", "Mercè Prova"
    assert_select "#messages li", /Quan és la calçotada/
    answer "Diumenge."
    assert_redirected_to gestio_conversation_path(@conversation)
    follow_redirect!
    assert_select "[role=status]", "Resposta enviada."
    assert_select "#messages li:last-child", /Anna Prova.*Diumenge\..*S'està enviant/m

    perform_enqueued_jobs
    get gestio_conversation_path(@conversation)
    assert_select "#messages li:last-child", text: /S'està enviant/, count: 0
    assert_select "#settle", 0
    assert_select "button", "Torna-la a obrir"
  end

  test "an answer after somebody else's is refused once, with what was typed" do
    open_one
    seen = css_select("input[name=seen]").first["value"]
    @conversation.answer "Dissabte.", by: @bernat, seen: @conversation.mark

    post gestio_conversation_answer_path(@conversation), params: {seen:, message: {body: "Diumenge."}}
    assert_response :conflict
    assert_select "[role=alert]", /hi ha hagut canvis/
    assert_select "#messages li", /Dissabte\./
    assert_select "textarea", /Diumenge\./

    answer "Diumenge."
    assert_response :see_other
    assert_equal 3, @conversation.messages.count
  end

  test "an empty answer says what is missing" do
    open_one
    answer " "
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Escriu la resposta/
  end

  test "an answer that did not leave says why" do
    Fake::PostmarkGateway.fail_with ApplicationGateway::Refused.new("Postmark: 406")
    open_one
    perform_enqueued_jobs { answer "Diumenge." }
    get gestio_conversation_path(@conversation)
    assert_select "#messages li:last-child", /Aquesta resposta no ha sortit\..*Postmark: 406/m
    assert_select "#settle"

    post gestio_conversation_settlement_path(@conversation), params: {as: "answered", seen: @conversation.reload.mark}
    get gestio_conversation_path(@conversation)
    assert_select "main", /Anna Prova va marcar que ja estava respost/
    assert_select "#messages li:last-child", text: /incidències/, count: 0
  end

  test "an answer that failed after it was opened again can be sent again" do
    Fake::PostmarkGateway.fail_with ApplicationGateway::Refused.new("Postmark: 406")
    open_one
    answer "Diumenge."
    @conversation.reload.reopen
    perform_enqueued_jobs
    Fake::PostmarkGateway.fail_with nil
    perform_enqueued_jobs { assert Incident.unsolved.sole.try_again }

    get gestio_conversation_path(@conversation)
    assert_response :success
    assert_equal [true, @anna], @conversation.reload.then { [it.answered?, it.settled_by] }
    assert_select "#messages li:last-child", text: /no ha sortit/, count: 0
  end

  test "a consent that somebody gave with the address of another is not shown as theirs" do
    question = Consent.question(:data_abroad, language: "ca")
    {merce: false, jordi: true}.each do |name, proven|
      Consent.give contacts(name), [question], answers: {data_abroad: question.read}.with_indifferent_access, form: "contact", proven: proven
      get gestio_contact_path(contacts(name))
      assert_select "#consents li p", text: /sense entrar al seu compte/, count: proven ? 0 : 1
    end
  end

  test "a member takes it, gives it to another and closes it" do
    open_one
    patch gestio_conversation_responsibility_path(@conversation), params: {member_id: @anna.id}
    follow_redirect!
    assert_select "#responsible", /Ho portes tu/
    assert_select "#responsible option", "Bernat Prova"
    patch gestio_conversation_responsibility_path(@conversation), params: {member_id: @bernat.id}
    assert_equal "Ara ho porta Bernat Prova.", flash[:notice]

    get gestio_conversation_path(@conversation)
    post gestio_conversation_settlement_path(@conversation), params: {as: "answered", seen: css_select("input[name=seen]").first["value"]}
    assert_redirected_to gestio_conversations_path
    get gestio_conversation_path(@conversation)
    assert_select "main", /Anna Prova va marcar que ja estava respost/
    delete gestio_conversation_settlement_path(@conversation)
    assert @conversation.reload.waiting?
  end

  test "it cannot be given to whoever has left the board, nor closed in another way" do
    open_one
    @bernat.remove by: @anna
    patch gestio_conversation_responsibility_path(@conversation), params: {member_id: @bernat.id}
    assert_response :not_found
    post gestio_conversation_settlement_path(@conversation), params: {as: "waiting", seen: @conversation.mark}
    assert_response :unprocessable_content
  end

  test "what somebody writes is text and runs nothing" do
    open_one %(<script>alert(1)</script><img src="https://example.org/x.png" onerror="alert(2)">)
    assert_select "#messages script, #messages img, #messages a", 0
    assert_select "#messages li", /<script>alert\(1\)/
    get gestio_conversations_path
    assert_select "main script, main img", 0
  end

  test "the page of a contact has what they wrote, and a conversation can be deleted" do
    open_one
    get gestio_contact_path(contacts(:merce))
    assert_select "#conversations li", /Quan és la calçotada/

    delete gestio_conversation_path(@conversation)
    assert_redirected_to gestio_conversations_path
    assert_empty Message.all
    get gestio_contact_path(contacts(:merce))
    assert_select "#conversations p", "No ens ha escrit mai."
  end

  test "a participant finds nothing here" do
    @conversation = conversation
    sign_in identities(:merce)
    [gestio_conversations_path, gestio_conversation_path(@conversation)].each do |path|
      get path
      assert_response :not_found
    end
  end

  private

  def open_one(*)
    @conversation = conversation(*)
    get gestio_conversation_path(@conversation)
  end

  def answer(body) = post(gestio_conversation_answer_path(@conversation), params: {seen: @conversation.reload.mark, message: {body:}})
end
