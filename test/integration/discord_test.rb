require "test_helper"
require "support/forgery_protection"
require "support/sample_expenses"

# What Discord sends when somebody uses the bot, signed as Discord does.
class DiscordTest < ActionDispatch::IntegrationTest
  include ForgeryProtection
  include SampleExpenses

  KEY = OpenSSL::PKey.generate_key("ED25519")
  DISCORD = Fake::DiscordGateway
  PHOTO = "https://cdn.discordapp.com/attachments/1/2/rebut.jpg?ex=1&hm=2"

  setup do
    @anna, @bernat = members(:anna, :bernat)
    DiscordAccount.link @anna, outside_id: "1", name: "anna"
    DiscordAccount.link @bernat, outside_id: "2", name: "bernat"
  end

  test "Discord's test call gets its answer, also while the part is off, and a wrong signature gets 401" do
    assert_equal({"type" => 1}, deliver({type: 1}))
    Part[:discord].switch_off
    assert_equal({"type" => 1}, deliver({type: 1}))

    deliver({type: 1}, signature: "00" * 64)
    assert_response :unauthorized
    deliver({type: 1}, signature: nil)
    assert_response :unauthorized
    deliver({type: 1}, keys: {})
    assert_response :unauthorized
    assert_empty WebhookEvent.all
  end

  test "the approve button of a linked member approves, and says who pressed it" do
    expense = sent
    changed = press("approve", expense, by: "2")

    assert_equal ["approved", @bernat, Time.current], expense.reload.values_at(:state, :decided_by, :decided_at)
    assert_equal [7, "L'avís\n✅ Aprovada per <@2>", {"parse" => [], "users" => []}], [changed["type"], *changed["data"].values_at("content", "allowed_mentions")]
    assert_equal [5], changed["data"]["components"].sole["components"].pluck("style")
  end

  test "it approves once, and the second one reads who did it" do
    expense = sent
    press("approve", expense, by: "2")
    version = expense.reload.version

    travel 1.minute
    {"1" => "Bernat Prova ja l'ha aprovada.", "2" => "Bernat Prova ja l'ha aprovada."}.each { |by, text| assert_said text, press("approve", expense, by:, version: 1) }
    assert_said "Bernat Prova ja l'ha aprovada.", press("refuse", expense, by: "1", version: 1)
    assert_equal [version, @bernat, 1.minute.ago], expense.reload.values_at(:version, :decided_by, :decided_at)
  end

  test "nobody but a current member can press it" do
    expense = sent
    assert_said(/Encara no sé qui ets/, press("approve", expense, by: "3"))
    assert @bernat.remove(by: @anna)
    assert_said(/Encara no sé qui ets/, press("approve", expense, by: "2"))
    assert_empty DiscordAccount.where(member: @bernat)

    Part[:discord].switch_off
    assert_said(/Discord està apagat/, press("approve", expense, by: "1"))
    assert_predicate expense.reload, :sent?
  end

  test "an account of somebody who is not of the board any more is nobody, also when its row is still there" do
    @bernat.update_columns removed_at: Time.current
    assert_nil DiscordAccount.member_of("2")
    assert_equal @anna, DiscordAccount.member_of("1")
    assert_empty DiscordAccount.of([@bernat])
  end

  test "an expense that changed since the notice, was deleted or lacks something is not approved" do
    expense = sent
    assert expense.correct(by: @anna, seen: expense.version, total: 900)
    assert_said(/ha canviat des de l'avís/, press("approve", expense, by: "2", version: expense.version - 1))
    assert_predicate expense.reload, :sent?

    outside = sent_from_outside
    lacking = press("approve", outside, by: "2")
    assert_said(/No s'ha pogut fer: .*Tria una activitat/, lacking)
    assert_equal "http://example.com/gestio/despeses/#{outside.id}/canvis", lacking["data"]["components"].sole["components"].sole["url"]
    assert_predicate outside.reload, :sent?

    outside.destroy!
    assert_said "Aquesta despesa ja no hi és.", press("approve", outside, by: "2")
  end

  test "the other button asks for the reason, and gives it back with it" do
    expense = sent
    form = press("refuse", expense, by: "2")
    field = form["data"]["components"].sole["component"]
    assert_equal [9, "refuse:#{expense.id}:#{expense.version}", true], [form["type"], form["data"]["custom_id"], field["required"]]
    assert_operator form["data"]["title"].length, :<=, 45
    assert_operator form["data"]["components"].sole["label"].length, :<=, 45

    empty = give_reason(form, "  ")
    assert_said(/Escriu el motiu/, empty)
    changed = give_reason(form, "Falta el número")
    assert_equal [7, "L'avís\n↩️ Tornada per <@2>"], [changed["type"], changed["data"]["content"]]
    assert_equal ["refused", "Falta el número", @bernat], expense.reload.values_at(:state, :refusal_reason, :decided_by)
    assert_said "Bernat Prova ja l'ha tornada.", give_reason(form, "Un altre")
  end

  test "a receipt sent with the command becomes an expense that waits for whoever sent it" do
    DISCORD.files = {PHOTO => File.binread(draw(60, 40))}
    said = nil
    perform_enqueued_jobs { said = send_receipt }

    assert_said "S'està desant el rebut…", said
    expense = DiscordReceipt.sole.expense
    assert_equal ["draft", @anna, "rebut.jpg", true], [expense.state, expense.submitted_by, expense.receipt.filename.to_s, expense.picture.attached?]
    assert_equal DISCORD.files[PHOTO], expense.receipt.download
    assert_equal [expense, nil, nil, "done"], DiscordReceipt.sole.values_at(:expense, :url, :reply_token, :state)
    answer = DISCORD.sent.last
    assert_equal ["/webhooks/1/a-token", 68, "«rebut.jpg» s'ha desat. Encara falta dir per a què era i enviar-ho."], [answer[:path], *answer[:content].values_at(:flags, :content)]
    assert_equal "http://example.com/gestio/despeses/#{expense.id}/canvis", answer[:content][:components].sole[:components].sole[:url]
    assert_predicate expense.proposals.sole, :done?
    assert_empty BoardNotice.where(subject: expense)
  end

  test "the menu of a message takes all of its files, and none of them twice" do
    DISCORD.files = {PHOTO => File.binread(draw(60, 40))}
    files = %w[7 8].map { attachment(it) }

    assert_difference -> { Expense.count }, 2 do
      perform_enqueued_jobs do
        assert_said "S'estan desant 2 rebuts…", send_message(files)
      end
      perform_enqueued_jobs { assert_said "Aquest rebut ja s'havia desat.", send_message(files) }
    end
    assert_said "Aquest missatge no té cap fitxer.", send_message([])
  end

  test "a member who is not linked sends no receipt" do
    assert_said(/Encara no sé qui ets/, send_receipt(by: "3"))
    assert_empty DiscordReceipt.all
  end

  test "a code of the workspace links the account, once" do
    DiscordAccount.delete_all
    sign_in @anna
    get gestio_discord_account_path
    assert_select "#code", 0
    post gestio_discord_account_path
    follow_redirect!
    code = css_select("#code code").text[%r{\A/compte codi:([A-Z2-9]{8})\z}, 1]
    assert_equal DiscordLinkCode.sole.code, code

    assert_said(/Aquest codi no serveix/, link_with("AAAAAAAA", by: "5"))
    assert_said "Fet, Anna Prova. A partir d'ara pots enviar rebuts i aprovar despeses des d'aquí.", link_with(" #{code.downcase} ", by: "5")
    assert_equal @anna, DiscordAccount.member_of("5")
    assert_said(/Aquest codi no serveix/, link_with(code, by: "6"))

    get gestio_discord_account_path
    assert_select "main", /Enllaçat amb «somebody5»/
    delete gestio_discord_account_path
    assert_empty DiscordAccount.all
  end

  test "a code is only for a quarter of an hour, the last one of each member, and for who is still of the board" do
    old = DiscordLinkCode.renew(@anna).code
    code = DiscordLinkCode.renew(@anna)
    assert_nil use(old)
    travel 15.minutes + 1.second
    assert_nil use(code.code)

    code = DiscordLinkCode.renew(@bernat)
    @bernat.update_columns removed_at: Time.current
    assert_nil use(code.code)
  end

  test "an account belongs to one member, and a member has one" do
    assert_equal @bernat, use(DiscordLinkCode.renew(@bernat).code.downcase.tr("a-z0-9", "ａ-ｚ０-９"), "1")
    assert_equal [[@bernat, "1"]], DiscordAccount.all.map { [it.member, it.outside_id] }
  end

  test "the page says that the part is off" do
    sign_in @anna
    Part[:discord].switch_off
    get gestio_discord_account_path
    assert_select "main a[href='#{gestio_parts_path}']", "Parts"
  end

  test "what Discord registers fits in its limits" do
    DiscordInteraction.commands.each do |command|
      assert_match(/\A[a-z]{1,32}\z/, command[:name]) unless command[:type]
      [command, *command[:options]].filter_map { it[:description] }.each { assert_includes 1..100, it.length }
    end
  end

  test "a receipt that somebody else posted is not saved, because its money would be owed to the wrong person" do
    assert_said(/Només qui ha penjat/, send_message([attachment], by: "1", author: "2"))
    assert_empty DiscordReceipt.all
  end

  private

  def deliver(body, signature: KEY, keys: {discord_public_key: KEY.raw_public_key.unpack1("H*")})
    body = body.to_json
    signature = signature.sign(nil, "1800000000#{body}").unpack1("H*") if signature.is_a?(OpenSSL::PKey::PKey)
    headers = {"Content-Type" => "application/json", "X-Signature-Timestamp" => "1800000000", "X-Signature-Ed25519" => signature}.compact
    protect_from_forgery { with_keys(**keys) { post "/hooks/discord", params: body, headers: } }
    response.parsed_body if response.successful?
  end

  def from(id) = {member: {user: {id:, username: "somebody#{id}"}}}

  def press(action, expense, by:, version: expense.version)
    deliver({type: 3, **from(by), message: {content: "L'avís"}, data: {custom_id: "#{action}:#{expense.id}:#{version}"}})
  end

  def give_reason(form, text, by: "2")
    deliver({type: 5, **from(by), message: {content: "L'avís"}, data: {custom_id: form["data"]["custom_id"], components: [{type: 18, component: {type: 4, custom_id: "reason", value: text}}]}})
  end

  def attachment(id = "7", url: PHOTO) = {id:, filename: "rebut.jpg", size: 100, url:, content_type: "image/jpeg"}

  def send_receipt(by: "1")
    deliver({type: 2, token: "a-token", **from(by), data: {name: "rebut", options: [{name: "fitxer", type: 11, value: "7"}], resolved: {attachments: {"7": attachment}}}})
  end

  def send_message(files, by: "1", author: by)
    deliver({type: 2, token: "a-token", **from(by), data: {name: "Desa el rebut", type: 3, target_id: "50", resolved: {messages: {"50": {id: "50", author: {id: author}, attachments: files}}}}})
  end

  def link_with(code, by:)
    deliver({type: 2, **from(by), data: {name: "compte", options: [{name: "codi", type: 3, value: code}]}})
  end

  def use(code, outside_id = "9") = DiscordLinkCode.use(code, outside_id:, name: "x")

  def assert_said(text, answer)
    assert_equal [4, 68], [answer["type"], answer["data"]["flags"]]
    assert_match text.is_a?(Regexp) ? text : /\A#{Regexp.escape text}\z/, answer["data"]["content"]
  end
end
