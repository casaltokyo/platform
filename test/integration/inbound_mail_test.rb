require "test_helper"
require "support/inbound_mails"
require "support/sample_conversations"

class InboundMailTest < ActionDispatch::IntegrationTest
  include InboundMails
  include SampleConversations

  setup do
    Conversation.destroy_all
    @anna, @bernat = members(:anna, :bernat)
    ActionMailer::Base.deliveries.clear
  end

  test "a mail opens a conversation, and nothing of it stays in the event" do
    arrive subject: "RE: Fwd: Classes  de català", id: "a@mail.example.com"
    assert_response :ok

    conversation = Conversation.sole
    assert_equal ["marta@example.com", "Marta Prova", "Classes de català", "waiting", nil], [conversation.email_address, conversation.name, conversation.subject, conversation.state, conversation.contact]
    assert_equal [["Bon dia! Quan comencen?", nil, "a@mail.example.com"]], conversation.messages.map { [it.body, it.email_address, it.mail_id] }
    assert_equal ["done", nil], WebhookEvent.sole.then { [it.state, it.payload] }
    assert_equal ["message"], BoardNotice.pluck(:kind)
  end

  test "without the password nothing gets in" do
    arrive password: "wrong"
    assert_response :unauthorized
    assert_empty [*WebhookEvent.all, *Conversation.all]
  end

  test "a mail that arrives twice is one message" do
    arrive id: "a@mail.example.com"
    arrive id: "a@mail.example.com"
    assert_equal [2, 1], [WebhookEvent.count, Message.count]
  end

  test "the true sender is found when the group wrote itself in its place" do
    from = "'Marta Prova' via Info <info@casal.tokyo>"
    arrive from:, signed: false, headers: {"X-Original-Sender" => "marta@example.com"}
    arrive from:, signed: false, headers: {"X-Original-Sender" => nil, "X-Original-From" => "Marta Prova <marta@example.com>"}
    arrive from:, signed: false, headers: {"X-Original-Sender" => nil}, reply_to: "Marta Prova <marta@example.com>"
    assert_equal [["marta@example.com", "Marta Prova"]] * 3, Conversation.all.map { [it.email_address, it.name] }

    arrive from:, headers: {"X-Original-Sender" => nil}, reply_to: "info@casal.tokyo"
    assert_equal 3, Conversation.count
    assert_match(/no se sap qui/, Incident.unsolved.sole.reason)
  end

  test "what we sent ourselves is not a message" do
    arrive from: "Casal <info@casal.tokyo>"
    assert_empty Conversation.all
    assert_empty Incident.all
  end

  test "the answer goes where the person asks for it, and the page still says who wrote" do
    arrive reply_to: "Oficina <oficina@example.com>", id: "a@mail.example.com"
    conversation = Conversation.sole
    assert_equal ["oficina@example.com", "marta@example.com"], [conversation.email_address, conversation.messages.sole.email_address]
    arrive from: "Oficina <oficina@example.com>", id: "b@mail.example.com", refers_to: "a@mail.example.com", text: "I el preu?"
    perform_enqueued_jobs { conversation.answer "Són 10 euros.", by: @anna, seen: conversation.reload.mark }
    sent = Fake::PostmarkGateway.sent.last.fetch(:mail)
    assert_equal "b@mail.example.com", sent.in_reply_to
    assert_match(/> I el preu\?/, sent.body.decoded.dup.force_encoding("UTF-8"))

    Conversation.destroy_all
    arrive reply_to: "Anna <#{@anna.email_address}>"
    assert_equal "marta@example.com", Conversation.sole.email_address
  end

  test "a name that looks like an address does not get the answer" do
    ['"altra@example.com" <oficina@example.com>', "altra@example.com <oficina@example.com>", '"Prova \\" <altra@example.com>" <oficina@example.com>',
      "Prova, Marta <oficina@example.com>", "oficina@example.com, Altra <altra@example.com>"].each do |reply_to|
      arrive reply_to: reply_to
      assert_equal "oficina@example.com", Conversation.order(:id).last.email_address, reply_to
    end
  end

  test "a reply that names no mail that we know goes to the conversation that we answered last" do
    2.times { arrive id: "#{it}@mail.example.com" }
    first, second = Conversation.order(:id).to_a
    [first, second].each { it.reload.answer "Al setembre.", by: @anna, seen: it.mark }
    arrive refers_to: "0@mail.example.com", text: "I el preu?"
    assert_operator first.reload.last_message_at, :>, second.reload.last_message_at
    arrive refers_to: "unknown@mail.example.com", text: "D'acord."
    assert_equal "D'acord.", second.messages.reload.last.body
  end

  test "somebody who is a contact is found, and a text in Japanese is answered in Japanese" do
    arrive from: "Mercè <#{contacts(:merce).email_address}>", text: "こんにちは。授業はいつですか。"
    assert_equal [contacts(:merce), "ja"], Conversation.sole.then { [it.contact, it.language] }
  end

  test "an answer of the workspace stays in the thread, and what the person writes back too" do
    arrive id: "a@mail.example.com"
    conversation = Conversation.sole
    perform_enqueued_jobs { conversation.answer "Al setembre.", by: @anna, seen: conversation.mark }

    sent = ActionMailer::Base.deliveries.sole
    assert_equal [["marta@example.com"], ["info@casal.tokyo"], "Re: Classes de català"], [sent.to, sent.from, sent.subject]
    assert_equal ["a@mail.example.com", "a@mail.example.com"], [sent.in_reply_to, sent.references]

    arrive text: "Gràcies!", refers_to: ["a@mail.example.com", sent.message_id]
    assert_equal 3, conversation.reload.messages.count
    assert conversation.waiting?
    arrive text: "Ho has rebut?", refers_to: "another-name@pm.example.net"
    assert_equal 4, conversation.messages.count
    arrive from: "Pol <pol@example.com>", refers_to: "another-name@pm.example.net"
    assert_equal 2, Conversation.count
  end

  test "somebody else in the thread is named, and does not get the answers" do
    arrive id: "a@mail.example.com"
    arrive from: "Pol Prova <pol@example.com>", text: "Jo també vinc.", refers_to: "a@mail.example.com"
    assert_equal ["marta@example.com", [nil, "pol@example.com"]], Conversation.sole.then { [it.email_address, it.messages.map(&:email_address)] }
  end

  test "an answer that a member gives from their own mail closes the conversation" do
    arrive id: "a@mail.example.com"
    answered_by_mail id: "b@mail.example.com"

    conversation = Conversation.sole
    assert_equal ["answered", @anna, @anna], [conversation.state, conversation.settled_by, conversation.responsible]
    assert_equal ["answer", @anna, nil], conversation.messages.last.then { [it.kind, it.member, it.dispatch] }
    assert_empty ActionMailer::Base.deliveries

    arrive text: "Gràcies", refers_to: "b@mail.example.com"
    assert_equal 3, conversation.reload.messages.count
  end

  test "one that is not surely of a member, or not to the person, answers nothing" do
    arrive id: "a@mail.example.com"
    answered_by_mail signed: false
    answered_by_mail headers: {"X-Spam-Tests" => ["DKIM_VALID_AU", "SPF_PASS"]}
    answered_by_mail from: "Anna <info@casal.tokyo>", headers: {"X-Original-Sender" => @anna.email_address}
    answered_by_mail headers: {"X-Spam-Score" => nil}
    ["#{@anna.email_address}, mallory@example.com", "#{@anna.email_address}, mallory @example.com", "\"#{@anna.email_address}\" <mallory@example.com>"].each { answered_by_mail from_line: it }
    answered_by_mail to: "info@casal.tokyo", cc: nil
    @bernat.remove by: @anna
    answered_by_mail from: "Bernat <#{@bernat.email_address}>"

    conversation = Conversation.sole
    assert conversation.waiting?
    assert_equal [*["received"] * 8, "note", "received"], conversation.messages.map(&:kind)
    assert_equal ["message"], BoardNotice.pluck(:kind)
  end

  test "a note among the members does not open again what is answered" do
    arrive id: "a@mail.example.com"
    answered_by_mail
    answered_by_mail to: "info@casal.tokyo", cc: nil, text: "Ben dit!"
    assert_equal ["answered", 3], Conversation.sole.then { [it.state, it.messages.count] }
  end

  test "neither a note nor what somebody else wrote reaches the person" do
    arrive id: "a@mail.example.com"
    answered_by_mail to: "info@casal.tokyo", cc: nil, text: "Aquesta persona no em cau bé.", id: "note@mail.example.com"
    answered_by_mail to: "info@casal.tokyo", cc: nil, text: "A mi tampoc.", id: "unsure@mail.example.com", signed: false
    arrive from: "Pol <pol@example.com>", text: "Soc en Pol.", refers_to: "a@mail.example.com", id: "pol@mail.example.com"
    conversation = Conversation.sole
    perform_enqueued_jobs { conversation.answer "Al setembre.", by: @anna, seen: conversation.mark }

    sent = ActionMailer::Base.deliveries.sole
    assert_match(/Al setembre\..*> Bon dia! Quan comencen\?/m, sent.body.decoded)
    assert_no_match(/cau bé|tampoc|Pol/, sent.body.decoded)
    assert_equal ["a@mail.example.com"] * 2, [sent.in_reply_to, sent.references]

    sign_in @anna
    get gestio_conversation_path(conversation)
    assert_select "#messages li", text: /Anna Prova · nota interna/, count: 1
  end

  test "an answer from before the last message leaves it waiting" do
    travel_to Time.zone.parse("2027-01-15 10:00")
    arrive id: "a@mail.example.com"
    travel 1.hour
    arrive refers_to: "a@mail.example.com", text: "I quant val?"
    answered_by_mail date: 30.minutes.ago
    assert Conversation.sole.waiting?
  end

  test "the answer that a program gives by itself opens nothing again" do
    arrive id: "a@mail.example.com"
    answered_by_mail
    arrive refers_to: "a@mail.example.com", text: "Soc de vacances.", headers: {"Auto-Submitted" => "auto-replied (vacation)"}
    assert_equal ["answered", 3], Conversation.sole.then { [it.state, it.messages.count] }
  end

  test "an answer that cannot leave waits again, whatever the members or a program wrote meanwhile" do
    note = -> { answered_by_mail to: "info@casal.tokyo", cc: nil, text: "Ja li he dit." }
    program = -> { arrive refers_to: "a@mail.example.com", text: "Soc de vacances.", headers: {"Auto-Submitted" => "auto-replied"} }
    arrive id: "a@mail.example.com"
    conversation = Conversation.sole
    sign_in @anna
    [note, program].each do |meanwhile|
      Fake::PostmarkGateway.fail_with ApplicationGateway::Refused.new("Postmark: 406")
      assert conversation.reload.answer("Al setembre.", by: @anna, seen: conversation.mark)
      meanwhile.call
      get gestio_conversation_path(conversation)
      assert_select "main p", text: /va marcar/, count: 0
      dispatch = conversation.reload.messages.answer.last.dispatch
      dispatch.carry_out if dispatch.pending?
      assert conversation.reload.waiting?
      assert_equal 1, dispatch.incidents.unsolved.count

      Fake::PostmarkGateway.fail_with nil
      next unless meanwhile == note
      perform_enqueued_jobs { dispatch.incidents.unsolved.sole.try_again }
      assert conversation.reload.answered?
    end
  end

  test "an answer that comes back waits again and says why, unless something was written since" do
    arrive id: "a@mail.example.com"
    conversation = Conversation.sole
    sign_in @anna
    perform_enqueued_jobs { conversation.answer("Al setembre.", by: @anna, seen: conversation.mark) }
    left = Fake::PostmarkGateway.sent.last.fetch(:mail).metadata.stringify_keys
    came_back({"Type" => "SoftBounce", "Metadata" => left})
    came_back({"Type" => "HardBounce", "Metadata" => {"delivery" => "none"}})
    assert conversation.reload.answered?

    dispatch = Message::Dispatch.sole
    dispatch.update! state: "in_progress"
    came_back({"Type" => "HardBounce", "Metadata" => left})
    assert conversation.reload.answered?
    dispatch.update! state: "done"
    travel(2.minutes) { perform_enqueued_jobs { UnfinishedWorkJob.perform_later } }
    assert conversation.reload.waiting?
    came_back({"Type" => "HardBounce", "Metadata" => left})
    assert conversation.reload.waiting?
    get gestio_conversation_path(conversation)
    assert_select "#messages li:last-child", /aquesta adreça no existeix/
    assert_equal [1], Incident.unsolved.pluck(:times)

    conversation.reload.settle "answered", by: @anna, seen: conversation.mark
    assert_empty Incident.unsolved
    perform_enqueued_jobs { conversation.tap(&:reopen).answer("Al setembre, dimarts.", by: @anna, seen: conversation.reload.mark) }
    conversation.reload.settle "no_answer", by: @anna, seen: conversation.mark
    came_back({"Type" => "HardBounce", "Metadata" => Fake::PostmarkGateway.sent.last.fetch(:mail).metadata.stringify_keys})
    assert conversation.reload.no_answer?
    assert_empty Incident.unsolved
  end

  test "what a program writes for a member, or about nothing that is here, is not kept" do
    program = {"Auto-Submitted" => "auto-replied (vacation)"}
    arrive id: "a@mail.example.com"
    answered_by_mail text: "Soc de vacances.", headers: program
    arrive from: "Nora <nora@example.com>", text: "Soc de vacances.", headers: program
    assert_equal ["waiting", %w[received]], Conversation.sole.then { [it.state, it.messages.map(&:kind)] }
    assert_equal 1, BoardNotice.where(kind: "message", subject: Conversation.sole).count
  end

  test "a member who wrote as anybody else is answered, not noted" do
    arrive from: "Anna <anna@example.com>", id: "a@mail.example.com"
    arrive from: "Anna <anna@example.com>", refers_to: "a@mail.example.com", text: "I una altra cosa."
    assert_equal ["waiting", %w[received received]], Conversation.sole.then { [it.state, it.messages.map(&:kind)] }
  end

  test "a file that cannot be written leaves the mail for another try, and nothing on the disk" do
    keys, disk = [], ActiveStorage::Blob.service
    disk.define_singleton_method(:upload) { |key, *rest, **options| (keys << key).many? ? raise(Errno::ENOSPC) : super(key, *rest, **options) }
    arrive files: [["a.pdf", "application/pdf", "%PDF"], ["b.pdf", "application/pdf", "%PDF"]]
    assert_equal [2, []], [keys.size, keys.select { disk.exist? it }]
    assert_empty [*Conversation.all, *ActiveStorage::Blob.where(key: keys)]

    disk.singleton_class.remove_method :upload
    travel 2.minutes
    perform_enqueued_jobs { UnfinishedWorkJob.perform_now }
    assert_equal ["%PDF"] * 2, Message.sole.files.map(&:download)
  ensure
    disk.singleton_class.remove_method :upload if disk.singleton_methods.include? :upload
  end

  test "scripts and pictures of a mail do nothing in the workspace" do
    script = "<script>alert(1)</script>"
    arrive text: "", html: "<title>Títol</title><style>p{}</style><p>Hola</p>#{script}<img src='https://spy.example.com/x.png' onerror='alert(2)'><p>Adéu &lt;b&gt;</p>",
      files: [["dibuix.svg", "image/svg+xml", "<svg xmlns='http://www.w3.org/2000/svg'>#{script}</svg>"], ["foto.png", "image/png", "no és una foto"]]
    message = Message.sole
    assert_equal "Hola\n\nAdéu <b>", message.body

    sign_in @anna
    get gestio_conversation_path(message.conversation)
    assert_select "#messages p", /Adéu <b>/
    assert_select "#messages script, #messages img, #messages svg, #messages style, #messages iframe, #messages object", 0
    links = css_select("#messages a").pluck("href")
    assert_equal message.files.map { private_file_path(it) }, links
    links.each do |link|
      get link
      assert_equal ["application/octet-stream", "nosniff"], [response.media_type, response.headers["x-content-type-options"]]
      assert_match(/\Aattachment;/, response.headers["content-disposition"])
    end
    assert_equal "no és una foto".b, response.body.b
  end

  test "HTML inside HTML without end is still a message" do
    arrive text: "", html: "#{"<div>" * 500}Hola#{"</div>" * 500}"
    assert_equal "Hola", Message.sole.body
  end

  test "the older mail below is folded" do
    arrive text: "Gràcies!\n\nEl dl., 11 de gen. 2027, Casal va escriure:\n\n> Al setembre.\n>\n> Anna\n"
    message = Message.sole
    assert_equal ["Gràcies!", "El dl., 11 de gen. 2027, Casal va escriure:\n\n> Al setembre.\n>\n> Anna"], [message.new_text.strip, message.quoted_text]
    message.update! body: "> a\n\nD'acord amb això."
    assert_equal ["> a\n\nD'acord amb això.", nil], [message.new_text, message.quoted_text]
  end

  test "a message without text can be read and answered" do
    arrive text: "", subject: "", files: [["a.pdf", "application/pdf", "%PDF"]]
    sign_in @anna
    get gestio_conversation_path(Conversation.sole)
    assert_select "#messages li", /\(sense text\)/
    get gestio_conversations_path
    assert_select "#unassigned li", /\(sense text\)/
    answered_by_mail text: "", refers_to: Message.sole.mail_id
    assert Conversation.sole.answered?
  end

  test "deleting a conversation leaves its text and its files nowhere" do
    arrive files: [["a.pdf", "application/pdf", "%PDF"]]
    blob = Message.sole.files.sole.blob
    path = blob.service.path_for(blob.key)
    assert File.exist?(path)
    perform_enqueued_jobs { Conversation.sole.destroy! }

    assert_not File.exist?(path)
    assert_empty [*Message.all, *ActiveStorage::Attachment.where(record_type: "Message"), *ActiveStorage::Blob.where(id: blob.id)]
    assert_empty WebhookEvent.where.not(payload: nil)
  end

  test "what somebody wrote before they were a contact shows with them, and goes with them" do
    arrive from: "Nora <nora@example.com>"
    contact = Contact.for("nora@example.com", name: "Nora Prova")
    sign_in @anna
    get gestio_contact_path(contact)
    assert_select "#conversations li", 1
    contact.destroy!
    assert_empty Conversation.all
  end

  test "what a contact wrote in the conversation of somebody else goes with them, and the rest stays" do
    arrive id: "a@mail.example.com"
    arrive from: "Nora <nora@example.com>", refers_to: "a@mail.example.com"
    arrive from: "Nora <nora@example.com>", reply_to: "escola@example.com"
    Contact.for("nora@example.com", name: "Nora Prova").destroy!
    assert_equal [["marta@example.com", 1]], Conversation.all.map { [it.email_address, it.messages.count] }
  end

  test "while the part is off nothing is kept" do
    parts(:inbox).switch_off
    arrive
    assert_response :ok
    arrive password: "wrong"
    assert_response :unauthorized
    assert_empty Conversation.all
    assert_empty WebhookEvent.all
  end

  test "a mail from somebody who had only tried the site is real, and so are they" do
    tried = Contact.for("marta@example.com", name: "Marta Prova", test_data: true)
    arrive
    assert_equal [tried, false, false], Conversation.order(:id).last.then { [it.contact, it.test_data, it.contact.test_data] }
  end

  private

  def came_back(report)
    with_keys postmark_webhook_password: PASSWORD do
      perform_enqueued_jobs do
        post hooks_postmark_path, params: {RecordType: "Bounce", Email: "marta@example.com", ID: SecureRandom.random_number(10**9)}.merge(report).to_json,
          headers: {"Content-Type" => "application/json", "Authorization" => ActionController::HttpAuthentication::Basic.encode_credentials("postmark", PASSWORD)}
      end
    end
  end
end
