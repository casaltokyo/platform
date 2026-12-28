require "test_helper"
require "support/inbound_mails"
require "support/sample_conversations"

class MessageReadingTest < ActionDispatch::IntegrationTest
  include InboundMails
  include SampleConversations

  READING = {topic: "classes", needs_answer: true, urgent: false, summary: "Vol saber quan comencen les classes.", draft: "Bon dia,\n\nComencen [data].\n\nCasal Català Tokyo", draft_in_catalan: nil}

  setup do
    @anna = members(:anna)
    Conversation.destroy_all
    sign_in @anna
  end

  test "a message is read, and its draft is edited and sent by a member" do
    answers READING
    arrive
    conversation = Conversation.sole
    get gestio_conversations_path
    assert_select "#unassigned li p", "Vol saber quan comencen les classes."
    assert_select "#unassigned li", /Classes/

    get gestio_conversation_path(conversation)
    assert_select "#reading", /Segons l'assistent:\s+Classes/
    assert_equal READING[:draft], css_select("textarea").text.delete_prefix("\n")
    assert_empty ActionMailer::Base.deliveries
    reading = css_select("input[name=reading]").first["value"]

    post gestio_conversation_answer_path(conversation), params: {seen: conversation.mark, reading:, message: {body: "Hola! Comencen [data]."}}
    assert_select "[role=alert]", /encara hi ha \[data\]/
    assert_equal ["Hola! Comencen [data].", reading], [css_select("textarea").text.strip, css_select("input[name=reading]").first["value"]]
    assert_empty Message.answer
    assert_equal ["［料金］", nil], ["【日時】9月［料金］", "【日時】9月"].map { |draft| Message::Reading.new(Proposal.new(answer: READING.merge(draft:))).gap_in(draft) }

    post gestio_conversation_answer_path(conversation), params: {seen: conversation.mark, reading:, message: {body: "Comencen al setembre."}}
    assert_equal ["accepted", @anna], Proposal.sole.then { [it.decision, it.decided_by] }
    follow_redirect!
    assert_select "#reading *", 0
    assert_empty css_select("textarea").text.strip
  end

  test "a gap of the draft is found also when a newer message came meanwhile" do
    answers READING
    arrive id: "a@mail.example.com"
    reading, conversation = Proposal.sole.id, Conversation.sole
    arrive only: CarryOutJob, refers_to: "a@mail.example.com", text: "I el preu?"
    post gestio_conversation_answer_path(conversation), params: {seen: conversation.reload.mark, reading:, message: {body: "Comencen [data]."}}
    assert_response :unprocessable_content
    assert_empty Message.answer
  end

  test "whoever wants to can write from nothing" do
    answers READING
    arrive
    get gestio_conversation_path(Conversation.sole, blank: 1)
    assert_empty css_select("textarea").text.strip
    assert_select "input[name=reading]", 0

    conversation = Conversation.sole
    post gestio_conversation_answer_path(conversation), params: {seen: conversation.mark, message: {body: "Hola."}}
    assert_equal "discarded", Proposal.sole.decision
  end

  test "several are closed in one press" do
    answers READING.merge(needs_answer: false)
    3.times { arrive from: "Botiga <botiga#{it}@example.com>" }
    get gestio_conversations_path
    form = css_select("#needless form").first
    post form["action"], params: URI.encode_www_form(form.css("input[name]").map { [it["name"], it["value"]] })
    assert_equal ["no_answer"] * 3, Conversation.pluck(:state)
  end

  test "somebody else who writes in a conversation that needed no answer takes it out from there" do
    answers READING.merge(needs_answer: false)
    arrive id: "a@mail.example.com"
    get gestio_conversations_path
    assert_select "#needless li", 1
    arrive from: "Pol <pol@example.com>", refers_to: "a@mail.example.com", text: "Hi ha hagut un accident."
    get gestio_conversations_path
    assert_select "#needless", 0
    assert_select "#unassigned li", 1

    arrive only: CarryOutJob, from: "Nora <nora@example.com>", id: "b@mail.example.com"
    arrive only: CarryOutJob, from: "Pol <pol@example.com>", refers_to: "b@mail.example.com"
    perform_enqueued_jobs
    assert_empty Proposal.to_decide.where(record: Conversation.last.messages.to_a)
    get gestio_conversations_path
    assert_select "#needless", 0
  end

  test "a thank you of the person does not hide what somebody else asked before it, until we answer" do
    answers READING.merge(needs_answer: false)
    arrive id: "a@mail.example.com"
    arrive from: "Pol <pol@example.com>", refers_to: "a@mail.example.com", text: "Hi puc venir jo també?"
    arrive refers_to: "a@mail.example.com", text: "Gràcies!"
    conversation = Conversation.sole
    assert_not conversation.reading.needs_answer?
    get gestio_conversations_path
    assert_select "#needless", 0
    assert_select "#unassigned li", 1

    conversation.answer "I tant.", by: members(:anna), seen: conversation.mark
    arrive refers_to: "a@mail.example.com", text: "Gràcies a tots!"
    get gestio_conversations_path
    assert_select "#needless li", 1
  end

  test "what the assistant says late of an older message is left when a newer one came" do
    answers READING
    arrive only: CarryOutJob, id: "a@mail.example.com"
    first = Proposal.sole
    arrive only: CarryOutJob, refers_to: "a@mail.example.com", text: "I el preu?"
    first.carry_out
    assert_equal "discarded", first.reload.decision
    perform_enqueued_jobs { Proposal.where.not(id: first.id).sole.carry_out_later }
    assert_equal 1, Proposal.to_decide.count
  end

  test "one who asks for the answer at another address is read too" do
    questions = []
    answers ->(fields) { READING.tap { questions << fields["thread"].last["text"] } }
    arrive id: "a@mail.example.com", reply_to: "escola@example.com", text: "Podem venir?"
    assert_equal ["Podem venir?"], questions
    arrive from: "Escola <escola@example.com>", refers_to: "a@mail.example.com", text: "Som trenta."
    assert_equal ["Podem venir?", "Som trenta."], questions
    arrive from: "Pol <pol@example.com>", refers_to: "a@mail.example.com", text: "Jo també vinc."
    assert_equal ["Podem venir?", "Som trenta."], questions
    assert_nil Conversation.sole.reading
  end

  test "nothing is asked without the key, nor of a message without words" do
    arrive text: "", files: [["a.pdf", "application/pdf", "%PDF"]]
    on_the_server { conversation }
    assert_equal [2, 0], [Message.count, Proposal.count]
  end

  test "a daily report is set apart, and is closed with the others in one press" do
    answers READING.merge(topic: "report", needs_answer: false, summary: "Vendes d'ahir.", draft: nil)
    arrive from: "Square <reports@example.com>", subject: "Daily sales"
    arrive from: "Botiga <botiga@example.com>"
    get gestio_conversations_path
    assert_select "#needless li h3", 2
    assert_select "#unassigned li", 0
    assert_equal %w[waiting waiting], Conversation.pluck(:state)

    form = css_select("#needless form").first
    arrive from: "Botiga <botiga@example.com>", refers_to: Message.last.mail_id, text: "Hola?"
    # As the browser sends it: the names and their order are those of the page.
    post form["action"], params: URI.encode_www_form(form.css("input[name]").map { [it["name"], it["value"]] })
    follow_redirect!
    assert_select "[role=status]", "S'ha tancat 1 conversa."
    assert_equal %w[no_answer waiting], Conversation.order(:id).pluck(:state)
  end

  test "a message of the form of the site is read too" do
    answers READING
    perform_enqueued_jobs { conversation }
    get gestio_conversations_path
    assert_select "#unassigned li p", READING[:summary]
  end

  test "what is urgent comes first" do
    answers ->(fields) { READING.merge(urgent: fields["thread"].last["text"].include?("porta")) }
    30.times { conversation "Quan comencen? #{it}" }
    perform_enqueued_jobs
    arrive text: "Soc a la porta i no obre ningú."
    order = Conversation.waiting.ids
    get gestio_conversations_path
    assert_equal [order.last, *order[..-2]].map { gestio_conversation_path(it) }, css_select("#unassigned li a").pluck("href")
    assert_select "#unassigned li:first-child", /Urgent/
    assert_select "#unassigned li", text: /Urgent/, count: 1
  end

  test "when the assistant fails, the message is there without its reading" do
    Fake::OpenRouterGateway.fail_with ApplicationGateway::Refused.new("402")
    arrive
    assert_equal ["Un missatge que l'assistent no ha pogut llegir"], Incident.unsolved.map(&:label)
    get gestio_conversations_path
    assert_select "#unassigned li", /Classes de català/
    conversation = Conversation.sole
    get gestio_conversation_path(conversation)
    assert_select "#messages li", /Quan comencen/
    assert_select "#reading *", 0

    post gestio_conversation_answer_path(conversation), params: {seen: conversation.mark, message: {body: "Al setembre."}}
    assert_empty Incident.unsolved
  end

  test "the assistant gets what the person wrote and our answers, and nothing of the others" do
    activities(:dinner).update_columns hidden_at: 1.day.ago
    questions = []
    answers ->(fields) { READING.tap { questions << fields } }
    arrive id: "a@mail.example.com"
    answered_by_mail to: "info@casal.tokyo", cc: nil, text: "Aquesta em cau malament."
    arrive from: "Pol <pol@example.com>", text: "Soc en Pol.", refers_to: "a@mail.example.com"
    answered_by_mail text: "Al setembre."
    arrive text: "Gràcies! I el preu?\n\n> Al setembre.", refers_to: "a@mail.example.com"

    assert_equal 2, questions.size
    assert_equal [["person", "Bon dia! Quan comencen?"], ["casal", "Al setembre."], ["person", "Gràcies! I el preu?"]], questions.last["thread"].map { it.values_at("from", "text") }
    assert_not_includes questions.to_s, "example.com>"
    assert_not_includes questions.to_s, "Marta"
    names = questions.last["activities"].pluck("name")
    assert_includes names, activities(:chestnuts).edition_for("ca").name
    assert_not_includes names, activities(:dinner).edition_for("ca").name
    assert questions.last["activities"].all? { it["page"].start_with?(Addressed.site) }
  end

  test "a draft with an address that is not ours is not shown" do
    ["Mira https://evil.example.com/a", "Escriu a mallory@example.com", "Entra a evil.example.com/pagament", "Escriu a a@évil.example.com", "Mira #{Addressed.site},https://evil.example.com", "Escriu a #{InboundMail::OURS}.jp", "Escriu a altre#{InboundMail::OURS}", "Escriu a altre.#{InboundMail::OURS}", "Mira #{Addressed.site.chomp("/")}.evil.example"].each do |draft|
      answers READING.merge(draft:)
      arrive
      get gestio_conversation_path(Conversation.last)
      assert_empty css_select("textarea").text.strip, draft
      assert_select "#reading", /Vol saber/
    end
    answers READING.merge(draft: "Escriu a info@casal.tokyo. メールはinfo@casal.tokyoまで。 O mira #{Addressed.site}ja/activitats, a les 10.30 h.")
    arrive
    get gestio_conversation_path(Conversation.last)
    assert_match "info@casal.tokyo", css_select("textarea").text
  end

  test "a draft in Japanese can be read in Catalan" do
    answers READING.merge(draft: "こんにちは。", draft_in_catalan: "Bon dia.")
    arrive
    get gestio_conversation_path(Conversation.sole)
    assert_select "#draft details p", "Bon dia."
  end

  test "a page that was open before shows the reading when it comes, and leaves what was typed" do
    answers READING
    arrive only: CarryOutJob
    conversation = Conversation.sole
    get gestio_conversation_path(conversation)
    assert_select "#reading [data-controller=wait][data-wait-url-value='#{gestio_conversation_reading_path(conversation, seen: conversation.mark)}']"
    get gestio_conversation_reading_path(conversation, seen: conversation.mark), as: :turbo_stream
    assert_response :no_content

    perform_enqueued_jobs
    get gestio_conversation_reading_path(conversation, seen: conversation.mark), as: :turbo_stream
    assert_equal ["reading"], css_select("turbo-stream").pluck("target")
    assert_includes response.body, "Té un esborrany de resposta."
  end

  test "a page that waits for a reading does not show the one of a message that is not on it" do
    answers READING
    arrive only: CarryOutJob, id: "a@mail.example.com"
    before = Conversation.sole.mark
    arrive only: CarryOutJob, refers_to: "a@mail.example.com", text: "I el preu?"
    2.times do
      get gestio_conversation_reading_path(Conversation.sole, seen: before), as: :turbo_stream
      assert_equal ["reading"], css_select("turbo-stream").pluck("target")
      assert_includes response.body, "hi ha hagut canvis"
      assert_not_includes response.body, READING[:summary]
      perform_enqueued_jobs
    end
  end

  test "a conversation with more than the assistant gets is not among those that need no answer" do
    answers READING.merge(needs_answer: false)
    arrive id: "a@mail.example.com", text: "Hi puc venir?"
    (Message::MOST_IN_THREAD - 1).times { arrive refers_to: "a@mail.example.com", text: "Gràcies!" }
    get gestio_conversations_path
    assert_select "#needless li", 1
    arrive refers_to: "a@mail.example.com", text: "Gràcies!"
    get gestio_conversations_path
    assert_select "#needless", 0

    arrive from: "Nora <nora@example.com>", text: "Bon dia. " * 3_000 + "Hi puc venir?"
    arrive from: "Pol <pol@example.com>", text: "Gràcies!", files: [["pregunta.pdf", "application/pdf", "%PDF"]]
    assert_equal [false] * 3, Conversation.all.map { it.reading.needs_answer? }
    get gestio_conversations_path
    assert_select "#needless", 0
  end

  test "an answer that never arrived is not taken for one" do
    threads = []
    answers ->(fields) { READING.merge(needs_answer: false).tap { threads << fields["thread"].pluck("from") } }
    arrive id: "a@mail.example.com"
    conversation = Conversation.sole
    conversation.answer "Al setembre.", by: @anna, seen: conversation.mark
    Message::Dispatch.sole.came_back
    arrive refers_to: "a@mail.example.com", text: "Gràcies!"
    assert_equal %w[person person], threads.last
    get gestio_conversations_path
    assert_select "#needless", 0

    Message::Dispatch.sole.update! state: "done"
    get gestio_conversations_path
    assert_select "#needless li", 1
  end

  test "a reading that nobody waits for any more asks nothing and leaves no incident" do
    answers READING
    arrive only: CarryOutJob
    conversation = Conversation.sole
    conversation.answer "Al setembre.", by: @anna, seen: conversation.mark
    Fake::OpenRouterGateway.fail_with ApplicationGateway::Refused.new("No")
    asked = Fake::OpenRouterGateway.sent.size
    Proposal.sole.carry_out
    assert_equal ["done", "discarded"], Proposal.sole.then { [it.state, it.decision] }
    assert_equal asked, Fake::OpenRouterGateway.sent.size
    assert_empty Incident.all

    arrive only: CarryOutJob, from: "Nora <nora@example.com>"
    nora = Conversation.order(:id).last
    late = Proposal.order(:id).last
    late.define_singleton_method(:settle) { |**changes| super(**changes).tap { nora.reload.settle("no_answer", by: nil, seen: nora.mark) if changes.key?(:sent) } }
    late.carry_out
    assert_equal ["done", "discarded"], [late.reload.state, late.decision]
    assert_empty Incident.all
  end

  test "a new message takes the place of the reading of the one before, and an answer that comes late is left out" do
    answers READING
    arrive id: "a@mail.example.com"
    arrive refers_to: "a@mail.example.com", text: "I el preu?"
    assert_equal ["discarded", nil], Proposal.order(:id).pluck(:decision)

    arrive only: CarryOutJob, refers_to: "a@mail.example.com", text: "Ja ho he trobat."
    conversation = Conversation.sole
    conversation.settle "no_answer", by: @anna, seen: conversation.mark
    perform_enqueued_jobs
    assert_empty Proposal.to_decide
  end

  test "what was asked and answered is encrypted, and goes with the message" do
    answers READING
    arrive
    row = Proposal.connection.select_one("SELECT sent, answer FROM proposals WHERE id = '#{Proposal.sole.id}'")
    assert_no_match(/comencen/, row.values.join)
    assert_equal "Bon dia! Quan comencen?", Proposal.sole.sent.dig("fields", "thread", 0, "text")
    Conversation.sole.destroy!
    assert_empty Proposal.all
  end

  test "what an earlier version kept without encryption can still be read" do
    arrive
    proposal = Proposal.sole
    Proposal.connection.execute "UPDATE proposals SET answer = '{\"topic\":\"other\"}' WHERE id = '#{proposal.id}'"
    assert_equal "other", Proposal.sole.answer["topic"]
  end

  private

  def answers(answer) = Fake::OpenRouterGateway.answers["message_reading"] = answer
end
