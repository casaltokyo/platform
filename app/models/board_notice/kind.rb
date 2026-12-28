# What Discord says for each kind of notice, and where the workspace shows the rest. A sentence can name an activity,
# an amount, a number, a task that says nothing of who a person is, or a kind of incident. It never says who
# somebody is nor what they wrote, because Discord keeps it.
#
# The sentences are in gestio.board_notices.kinds, and a new kind needs an example in
# test/support/sample_board_notices.rb. What a kind asks of its subject:
#
#   page     the route where the workspace shows it, and its arguments
#   waits    asked right before it is sent, because somebody can have dealt with it
#   people   the members to call
#   details  what fills in the sentence
#   buttons  besides the one that opens the page
class BoardNotice::Kind
  TEXTS = "gestio.board_notices"

  def self.[](name) = ALL.fetch(name)

  def self.of_activity(activity) = [:gestio_activity_text, {activity_id: activity.id, language: activity.language_written}]
  def self.name_of(activity) = {activity: activity.name || I18n.t("gestio.records.untitled", locale: :ca)}
  def self.yens(amount) = "#{amount.to_fs(:delimited, delimiter: ".")} ¥"

  # An expense from outside can be without an activity until a member chooses it.
  def self.about_expense(expense)
    activity = expense.activity ? name_of(expense.activity) : {activity: I18n.t("no_activity", scope: TEXTS, locale: :ca)}
    {**activity, amount: yens(expense.total), count: expense.warnings.size}
  end

  # For what goes to the guests of an activity once a member approves it. The record answers activity and waiting?.
  def self.for_guests = {page: -> { BoardNotice::Kind.of_activity activity }, waits: -> { waiting? }, details: -> { BoardNotice::Kind.name_of activity }}

  def initialize(name, page:, waits: -> { true }, people: -> { [] }, details: -> { {} }, buttons: -> { [] })
    @name, @page, @waits, @people, @details, @buttons = name, page, waits, people, details, buttons
  end

  def waits?(subject) = subject.instance_exec(&@waits)
  def people(subject) = subject.instance_exec(&@people)
  def sentence(subject) = I18n.t(@name, scope: "#{TEXTS}.kinds", locale: :ca, **subject.instance_exec(&@details))
  def buttons(subject) = [*subject.instance_exec(&@buttons), link(subject)]

  def link(subject)
    route, arguments = subject.instance_exec(&@page)
    {label: I18n.t("open", scope: TEXTS, locale: :ca), url: Rails.application.routes.url_helpers.public_send(:"#{route}_url", **arguments.to_h, **ActionMailer::Base.default_url_options)}
  end

  about_activity = {page: -> { BoardNotice::Kind.of_activity self }, details: -> { BoardNotice::Kind.name_of self }}

  ALL = {
    "activity_cancelled" => {**about_activity, waits: -> { cancelled? }},
    "calendar_repair" => {page: -> { :gestio_calendars }, details: -> { {count: repaired.size} }},
    "course_called_off" => {**about_activity, waits: -> { cancelled? }},
    "course_goes_ahead" => {**about_activity, waits: -> { goes_ahead_at? && !cancelled? }},
    "details" => about_activity,
    "donation" => {page: -> { :gestio_payments }, details: -> { {amount: BoardNotice::Kind.yens(amount)} }},
    "expense_sent" => {page: -> { [:edit_gestio_expense, {id:}] }, waits: -> { sent? }, buttons: -> { DiscordInteraction.decisions_about self }, details: -> { BoardNotice::Kind.about_expense self }},
    "guest_notice" => for_guests,
    "guest_notice_tomorrow" => for_guests,
    "incident" => {page: -> { :gestio_incidents }, waits: -> { closed_at.nil? }, details: -> { {incident: label} }},
    "late_message" => {page: -> { [:gestio_conversation, {id:}] }, waits: -> { late? }, people: -> { [*responsible] }},
    "message" => {page: -> { [:gestio_conversation, {id:}] }, waits: -> { waiting? }, people: -> { [*responsible] }},
    "payment_returned" => {page: -> { :gestio_payments }, details: -> { {amount: BoardNotice::Kind.yens(amount)} }},
    "photos_sent" => {page: -> { [:gestio_held_album, {id: album.id}] }, waits: -> { album&.photos&.held&.any? }, details: -> { {**BoardNotice::Kind.name_of(self), count: album.photos.held.count} }},
    "recap" => about_activity,
    "refund_list" => {page: -> { [:gestio_activity_refunds, {activity_id: id}] }, waits: -> { Activity::RefundList.new(self).any? }, details: -> { BoardNotice::Kind.name_of self }},
    "refund_request" => {page: -> { :gestio_refunds }, waits: -> { waiting? }, details: -> { {amount: BoardNotice::Kind.yens(amount)} }},
    "save_the_date" => about_activity,
    "sold_out" => {**about_activity, waits: -> { told_full_at? }},
    "task_due" => {page: -> { [:edit_gestio_task, {id:}] }, waits: -> { Task.waiting.exists?(id:, due_on: ..Date.current) }, people: -> { people }, details: -> { {task: name} }}
  }.to_h { |name, asked| [name, new(name, **asked)] }.freeze
end
