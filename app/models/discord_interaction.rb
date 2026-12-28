# What somebody did with the bot on Discord: a command, a button or a form. answer is what Discord shows, and it has to
# leave within three seconds. Only a member who has linked their account can do anything but link it.
class DiscordInteraction
  TEXTS = "gestio.discord"

  PING, COMMAND, BUTTON, FORM = 1, 2, 3, 5
  # The kinds of an answer. CHANGE writes over the message whose button was pressed.
  PONG, SAY, CHANGE, ASK = 1, 4, 7, 9

  IN_THE_MENU_OF_A_MESSAGE = 3
  TEXT_OPTION, FILE_OPTION = 3, 11
  LABEL, FIELD, PARAGRAPH = 18, 4, 2
  LONGEST_REASON = 500

  # What Discord registers. The names are also what comes back.
  LINK, RECEIPT, RECEIPT_OF_MESSAGE = "compte", "rebut", "Desa el rebut"

  class << self
    def commands
      [{name: LINK, description: text("commands.link"), options: [{type: TEXT_OPTION, name: "codi", description: text("commands.code"), required: true}]},
        {name: RECEIPT, description: text("commands.receipt"), options: [{type: FILE_OPTION, name: "fitxer", description: text("commands.file"), required: true}]},
        {name: RECEIPT_OF_MESSAGE, type: IN_THE_MENU_OF_A_MESSAGE}]
    end

    # The version is that of the expense that the notice speaks of: a later one has to be looked at.
    def decisions_about(expense)
      [{label: text("approve"), id: "approve:#{expense.id}:#{expense.version}", style: DiscordMessage::YES},
        {label: text("refuse"), id: "refuse:#{expense.id}:#{expense.version}", style: DiscordMessage::NO}]
    end

    def text(name, **) = I18n.t(name, scope: TEXTS, locale: :ca, **)
  end

  delegate :text, to: :class

  def initialize(sent)
    @sent = sent
  end

  def answer
    return {type: PONG} if @sent["type"] == PING
    return say("off") unless Part.on?(:discord)
    return link_account if command?(LINK)
    return say("not_linked") unless member

    case @sent["type"]
    when COMMAND then take_receipts
    when BUTTON then press
    when FORM then refuse
    end
  end

  private

  def data = @sent["data"]
  def command?(name) = @sent["type"] == COMMAND && data["name"] == name
  def user = @sent["member"]["user"]
  def member = @_member ||= DiscordAccount.member_of(user["id"])

  def say(name, buttons: [], **) = {type: SAY, data: DiscordMessage.new(text(name, **), buttons:, only_you: true).to_h}

  def link_account
    linked = DiscordLinkCode.use(data["options"].first["value"], outside_id: user["id"], name: user["username"])
    linked ? say("linked", name: linked.name) : say("wrong_code")
  end

  def take_receipts
    return say("receipts.not_yours") if command?(RECEIPT_OF_MESSAGE) && message_of_receipt["author"]["id"] != user["id"]

    files = attachments
    return say("no_file") if files.empty?

    taken = files.filter_map { DiscordReceipt.take it, member:, reply_token: @sent["token"] }
    taken.any? ? say("receipts.saving", count: taken.size) : say("receipts.here_already")
  end

  def attachments
    return message_of_receipt["attachments"] if command?(RECEIPT_OF_MESSAGE)

    data["resolved"]["attachments"].values
  end

  def message_of_receipt = data["resolved"]["messages"][data["target_id"]]

  def pressed = data["custom_id"].split(":")

  def press
    action, id, version = pressed
    expense = Expense.find_by(id:) or return say("gone")

    if action == "approve"
      decide(expense, "approved") { expense.approve by: member, seen: version }
    elsif expense.sent? && expense.version.to_s == version
      ask_for_reason
    else
      too_late expense
    end
  end

  def refuse
    _, id, version = pressed
    expense = Expense.find_by(id:) or return say("gone")

    decide(expense, "refused") { expense.refuse by: member, seen: version, reason: data["components"].first["component"]["value"] }
  end

  def ask_for_reason
    field = {type: FIELD, custom_id: "reason", style: PARAGRAPH, max_length: LONGEST_REASON, required: true}
    {type: ASK, data: {custom_id: data["custom_id"], title: text("reason.title"), components: [{type: LABEL, label: text("reason.label"), component: field}]}}
  end

  def decide(expense, decision)
    return changed_notice(expense, decision) if yield

    say("not_done", reason: expense.errors.full_messages.to_sentence, buttons: [link_to(expense)])
  rescue Expense::Conflict
    too_late expense
  end

  # The notice stays for everybody, without the buttons that decide.
  def changed_notice(expense, decision)
    line = text(decision, member: "<@#{user["id"]}>")
    {type: CHANGE, data: DiscordMessage.new("#{@sent["message"]["content"]}\n#{line}", buttons: [link_to(expense)]).to_h}
  end

  def too_late(expense)
    expense.reload
    return say("changed", buttons: [link_to(expense)]) unless expense.decided_by

    say("#{expense.state}_already", name: expense.decided_by.name, buttons: [link_to(expense)])
  end

  def link_to(expense) = BoardNotice::Kind["expense_sent"].link(expense)
end
