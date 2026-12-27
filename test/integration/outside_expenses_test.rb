require "test_helper"
require "support/rate_limits"
require "support/sample_expenses"

class OutsideExpensesTest < ActionDispatch::IntegrationTest
  include RateLimits
  include SampleExpenses

  setup do
    @entity = outside_entities(:friends)
    @link = outside_link
  end

  test "somebody without an account sends a receipt, and sees how it is" do
    get outside_expenses_path(secret: @link.secret)
    assert_select "main", /Grup de prova · Dolors/
    send_receipt

    assert_redirected_to outside_expenses_path(secret: @link.secret)
    follow_redirect!
    expense = @link.expenses.sole
    assert_equal ["sent", @entity, "Botiga de prova", 1_100, nil], [expense.state, expense.outside_entity, expense.supplier, expense.total, expense.submitted_by]
    assert_select "[role=status]", /Hem rebut el teu rebut/
    assert_select "main li", 1
    assert_select "main li", /Botiga de prova.*pendent de revisar/m

    assert expense.approve(by: members(:anna), seen: expense.version, activity_choice: "running")
    get outside_expenses_path(secret: @link.secret)
    assert_select "main li", /acceptat/
  end

  test "one that was given back shows the reason, and is corrected and sent again" do
    expense = sent_from_outside(personal_link: @link)
    expense.refuse by: members(:anna), seen: expense.version, reason: "No es llegeix el total"
    get outside_expenses_path(secret: @link.secret)
    assert_select "main li", /s'ha de corregir.*Motiu: No es llegeix el total/m
    assert_select "main", text: /Anna/, count: 0

    get outside_expense_path(id: expense, secret: @link.secret)
    assert_select "main", /No es llegeix el total/
    correct expense, total: "990", receipt: photo(50)
    assert_redirected_to outside_expenses_path(secret: @link.secret)
    assert_equal ["sent", 990, nil], expense.reload.values_at(:state, :total, :refusal_reason)
    assert_equal 50, Vips::Image.new_from_buffer(expense.receipt.download, "").width
  end

  test "a correction with a file that is no receipt keeps the one that is there" do
    expense = sent_from_outside(personal_link: @link)
    expense.refuse by: members(:anna), seen: expense.version, reason: "No es llegeix"
    correct expense, receipt: Rack::Test::UploadedFile.new(in_file("a.txt") { File.write it, "Gots" }, "image/jpeg", original_filename: "a.txt")

    assert_response :unprocessable_content
    assert_select "#receipt-errors [role=alert]", 1
    assert_select "#receipt-errors [role=alert]", /no és una foto/
    assert_equal "refused", expense.reload.state
    assert_equal 60, Vips::Image.new_from_buffer(expense.receipt.download, "").width
  end

  test "a new file that was not saved with a correction is asked for again" do
    expense = sent_from_outside(personal_link: @link)
    expense.refuse by: members(:anna), seen: expense.version, reason: "No es llegeix"
    correct expense, total: "", receipt: photo(50)
    assert_response :unprocessable_content
    assert_select "#receipt-errors [role=alert]", "No s'ha desat. Torna a triar el fitxer."

    correct expense, seen: 0, receipt: photo(50)
    assert_response :conflict
    assert_select "#receipt-errors [role=alert]", "No s'ha desat. Torna a triar el fitxer."
    assert_equal 60, Vips::Image.new_from_buffer(expense.reload.receipt.download, "").width

    correct expense, total: ""
    assert_select "#total-errors [role=alert]"
    assert_select "#receipt-errors [role=alert]", 0
  end

  test "a receipt that lacks something is kept, and only what lacks is asked for" do
    send_receipt total: ""
    assert_response :unprocessable_content
    expense = @link.expenses.sole
    assert_select "#total-errors [role=alert]"
    assert_select "#receipt-errors [role=alert]", 0
    assert_select "form[action='#{outside_expense_path(id: expense)}'] input[name='expense[supplier]'][value='Botiga de prova']"

    correct expense, total: "1100"
    assert_equal "sent", expense.reload.state
  end

  test "without a receipt, or with a file that is none, nothing is kept" do
    send_receipt receipt: nil
    assert_response :unprocessable_content
    assert_select "#receipt-errors [role=alert]", "Tria una foto o un PDF del rebut."
    assert_select "input[name='expense[supplier]'][value='Botiga de prova']"

    send_receipt receipt: Rack::Test::UploadedFile.new(in_file("a.txt") { File.write it, "Gots" }, "image/jpeg", original_filename: "a.txt")
    assert_select "#receipt-errors [role=alert]", 1
    assert_select "#receipt-errors [role=alert]", /no és una foto/
    assert_empty @link.expenses
  end

  test "whoever has the link sees nothing that was sent with another, nor anything else of the Casal" do
    other = sent_from_outside(personal_link: outside_link(person: "Oriol"), supplier: "Forn aliè")
    ours = approved(receipt(60, 40), supplier: "Botiga del Casal")
    get outside_expenses_path(secret: @link.secret)
    assert_response :success
    assert_select "main li", 0
    ["Forn aliè", "Botiga del Casal", "Oriol", "Anna Prova"].each { assert_not_includes response.body, it }

    [other, ours].each do |expense|
      [[:get, {}], [:patch, {seen: expense.version, expense: typed}], [:delete, {seen: expense.version}]].each do |verb, params|
        public_send verb, outside_expense_path(id: expense), params: {secret: @link.secret, **params}
        assert_response :not_found, verb
      end
      get private_file_path(id: expense.receipt.attachment, secret: @link.secret)
      assert_response :not_found
    end
    get gestio_expenses_path(secret: @link.secret)
    assert_redirected_to sign_in_path
  end

  test "the receipt opens with the link that sent it, and the proof of a payment does not" do
    expense = sent_from_outside(personal_link: @link)
    get private_file_path(id: expense.receipt.attachment, secret: @link.secret)
    assert_response :success
    assert_equal expense.receipt.download, response.body.b

    expense.correct by: members(:anna), seen: expense.version, payment_proof_arrival: Expense::Arrival.new(pdf)
    get private_file_path(id: expense.payment_proof.attachment, secret: @link.secret)
    assert_response :not_found
    get private_file_path(id: expense.receipt.attachment)
    assert_response :not_found
    @link.cancel by: members(:anna)
    get private_file_path(id: expense.receipt.attachment, secret: @link.secret)
    assert_response :not_found
  end

  test "a link that was cancelled, has ended, or is for something else opens nothing" do
    preview = PersonalLink.create!(task: "preview", subject: posts(:calcotada), person: "Mercè", added_by: members(:anna), expires_at: 1.day.from_now)
    ended = outside_link.tap { it.update! expires_at: 1.minute.ago }
    @link.cancel by: members(:bernat)

    [preview.secret, ended.secret, @link.secret, "x", nil].each do |secret|
      get outside_expenses_path(secret:)
      assert_response :not_found
      post outside_expenses_path, params: {secret:, expense: typed(receipt: photo)}
      assert_response :not_found
    end
    assert_empty Expense.where.not(outside_entity: nil)
  end

  test "only the activities that visitors can see are offered, and no other is accepted" do
    shown = announced(Date.new(2026, 11, 15), "Trobada")
    draft_name = shown.save_draft("ca", seen: shown.newest_edition("ca").mark, by: nil, title: "Nom secret", blocks: [])
    internal = Activity.create!(kind_name: "internal", starts_at: 2.days.ago, ends_at: 1.day.ago)
    tentative = activity_on(Date.new(2026, 11, 20), "Una sorpresa")
    hidden = announced(Date.new(2026, 11, 16), "Amagada").tap { it.update! hidden_at: Time.current }
    others = [[2025, 11, 30], [2027, 3, 2]].map { announced(Date.new(*it), "Massa lluny") } << announced(Date.new(2026, 12, 17), "Cancel·lada").tap { assert it.cancel(by: members(:anna)) }
    get outside_expenses_path(secret: @link.secret)

    offered = css_select("select[name='expense[activity_choice]'] option")
    assert_includes offered.map(&:text), "Trobada (15/11/2026)"
    assert_predicate draft_name, :draft?
    assert_empty offered.pluck("value") & [internal, tentative, hidden, *others].map(&:id)
    ["Nom secret", "Una sorpresa", "Amagada"].each { assert_not_includes response.body, it }

    [internal.id, tentative.id, others.last.id, "running"].each do |choice|
      send_receipt activity_choice: choice
      assert_nil @link.expenses.order(:id).last.activity, choice
    end
    send_receipt activity_choice: shown.id
    assert_equal shown, @link.expenses.order(:id).last.activity
  end

  test "no activity is offered while their part is off" do
    announced(Date.new(2026, 11, 15), "Trobada")
    Part[:activities].switch_off
    get outside_expenses_path(secret: @link.secret)

    assert_select "input[name='expense[supplier]']"
    assert_not_includes response.body, "Trobada"
  end

  test "an activity that the treasurer chose, and that the form cannot show, is not lost when it is sent again" do
    expense = sent_from_outside(personal_link: @link)
    expense.correct by: members(:anna), seen: expense.version, activity_choice: "running"
    expense.refuse by: members(:anna), seen: expense.version, reason: "Falta el nom"
    correct expense, activity_choice: ""

    assert_equal ["sent", activities(:running)], [expense.reload.state, expense.activity]
  end

  test "what the board changed meanwhile is not overwritten, and what was typed stays" do
    expense = sent_from_outside(personal_link: @link)
    expense.refuse by: members(:anna), seen: expense.version, reason: "Falta el nom"
    old = expense.version
    expense.replace_receipt Expense::Arrival.new(receipt(50, 40)), by: members(:anna), seen: expense.version
    correct expense, seen: old, supplier: "Forn de prova"

    assert_response :conflict
    assert_select "[role=alert]", /ha canviat mentre tenies la pàgina oberta/
    assert_select "input[name='expense[supplier]'][value='Forn de prova']"
    correct expense, seen: css_select("form input[name=seen]").first["value"], supplier: "Forn de prova"
    assert_equal ["sent", "Forn de prova"], expense.reload.values_at(:state, :supplier)

    correct expense, seen: expense.version, supplier: "Un altre"
    assert_response :unprocessable_content
    assert_equal "Forn de prova", expense.reload.supplier
  end

  test "one that was not sent, or was given back, can be deleted, and one that was sent cannot" do
    expense = sent_from_outside(personal_link: @link)
    delete outside_expense_path(id: expense), params: {secret: @link.secret, seen: expense.version}
    assert Expense.exists?(expense.id)
    get outside_expense_path(id: expense, secret: @link.secret)
    assert_redirected_to outside_expenses_path(secret: @link.secret)

    old = expense.version
    expense.refuse by: members(:anna), seen: expense.version, reason: "Repetida"
    delete outside_expense_path(id: expense), params: {secret: @link.secret, seen: old}
    follow_redirect!
    assert_select "[role=alert]", /ha canviat mentre tenies la pàgina oberta/
    assert Expense.exists?(expense.id)
    delete outside_expense_path(id: expense), params: {secret: @link.secret, seen: expense.version}
    assert_not Expense.exists?(expense.id)
  end

  test "the page and its messages are in Japanese at the address in Japanese" do
    get outside_expenses_path(secret: @link.secret)
    get css_select("header a[hreflang=ja]").first["href"]
    assert_select "h1", I18n.t("open.outside_expenses.index.title", locale: :ja)

    {receipt: nil, issued_on: "2026-12-24"}.each do |field, wrong|
      post outside_expenses_path(locale: "ja"), params: {secret: @link.secret, expense: typed(:receipt => photo, field => wrong)}
      assert_response :unprocessable_content
      assert_select "##{field}-errors [role=alert]", I18n.t({receipt: "no_receipt", issued_on: "in_the_future"}[field], scope: "expenses.refusals", locale: :ja)
    end
    post outside_expenses_path(locale: "ja"), params: {secret: @link.secret, expense: typed(receipt: Rack::Test::UploadedFile.new(in_file("a.txt") { File.write it, "Gots" }, "image/jpeg", original_filename: "a.txt"))}
    assert_select "#receipt-errors [role=alert]", I18n.t("photos.refusals.other_type", name: "a.txt", locale: :ja)
    expense = @link.expenses.sole
    patch outside_expense_path(id: expense, locale: "ja"), params: {secret: @link.secret, seen: expense.version, expense: typed(receipt: photo, total: "")}
    assert_select "#receipt-errors [role=alert]", I18n.t("expenses.refusals.choose_again", locale: :ja)
    2.times { patch outside_expense_path(id: expense, locale: "ja"), params: {secret: @link.secret, seen: 0, expense: typed} }
    follow_redirect!
    assert_select "[role=alert]", I18n.t("open.outside_expenses.changed", locale: :ja)
    assert_select "main li", /#{I18n.t("open.outside_expenses.index.states.sent", locale: :ja)}/
  end

  test "the page is never stored nor listed, and the log has neither the secret nor what was typed" do
    log = StringIO.new
    Rails.logger.broadcast_to(logger = ActiveSupport::Logger.new(log))
    get outside_expenses_path(secret: @link.secret)
    assert_equal ["no-store", true], [response.headers["cache-control"], css_select("meta[name=robots][content=noindex]").any?]
    send_receipt
    Rails.logger.stop_broadcasting_to logger

    assert_includes log.string, "OutsideExpensesController#create"
    [@link.secret, "Botiga de prova"].each { assert_not_includes log.string.lines.grep(/Parameters|Started|Redirected/).join, it }
  end

  test "neither the page nor its receipts are there while the part is off, and the board still opens them" do
    receipt = sent_from_outside(personal_link: @link).receipt.attachment
    Part[:expenses].switch_off
    [outside_expenses_path(secret: @link.secret), private_file_path(id: receipt, secret: @link.secret)].each do |address|
      get address
      assert_response :not_found, address
    end
    sign_in members(:anna)
    get private_file_path(id: receipt)
    assert_response :success
  end

  test "whoever sends too many has to wait" do
    with_rate_limits { 31.times { send_receipt receipt: nil } }
    assert_redirected_to outside_expenses_path(secret: @link.secret)
  end

  test "a member makes a link for one person, and any other member cancels it" do
    sign_in members(:anna)
    post gestio_outside_entity_links_path(@entity), params: {person: "Oriol"}
    follow_redirect!
    link = @entity.personal_links.find_by!(person: "Oriol")
    assert_equal [members(:anna), Date.new(2027, 12, 31)], [link.added_by, link.expires_at.to_date]
    address = css_select("input[data-clipboard-target=source]").pluck("value").find { it.include? CGI.escape(link.secret) }
    post gestio_outside_entity_links_path(@entity), params: {person: " "}
    follow_redirect!
    assert_select "[role=alert]", "Escriu per a qui és l'enllaç."

    reset!
    get address
    assert_response :success
    sign_in members(:bernat)
    delete gestio_outside_entity_link_path(@entity, link)
    assert_equal members(:bernat), link.reload.cancelled_by
    reset!
    get address
    assert_response :not_found
  end

  test "an entity is added, renamed and deleted, and stays while it has receipts" do
    sign_in members(:anna)
    post gestio_outside_entities_path, params: {outside_entity: {name: ""}}
    assert_response :unprocessable_content
    post gestio_outside_entities_path, params: {outside_entity: {name: "Un altre grup"}}
    entity = OutsideEntity.find_by!(name: "Un altre grup")
    follow_redirect!
    patch gestio_outside_entity_path(entity), params: {settings_read: css_select("input[name=settings_read]").sole["value"], outside_entity: {name: "Grup nou"}}
    assert_equal "Grup nou", entity.reload.name
    delete gestio_outside_entity_path(entity)
    assert_not OutsideEntity.exists?(entity.id)

    sent_from_outside personal_link: @link
    delete gestio_outside_entity_path(@entity)
    follow_redirect!
    assert_select "[role=alert]", /Ja ha enviat rebuts/
    assert_select "main li", /Dolors \(Grup de prova\) · no pagada pel Casal · per aprovar/
  end

  test "the treasurer sees who sent it and that the Casal did not pay it, and the totals tell it apart" do
    expense = sent_from_outside(personal_link: @link, total: 300)
    sign_in members(:anna)
    get edit_gestio_expense_path(expense)
    assert_select "#state", /Enviada per Dolors \(Grup de prova\)/
    assert_select "#paid-outside", /No l'ha pagada el Casal, sinó Grup de prova/
    assert_select "input[name='expense[payment_method]']", 0
    post gestio_expense_refusal_path(expense), params: {seen: expense.version, reason: "Falta el nom"}
    follow_redirect!
    assert_select "[role=status]", /Dolors \(Grup de prova\)/
    assert expense.reload.submit(seen: expense.version)
    patch gestio_expense_approval_path(expense), params: {seen: expense.version, expense: typed(total: 300, activity_choice: "running", grant_line: "L1", grant_year_id: grant_years(:year_2026).id)}
    assert_redirected_to gestio_expenses_path

    get gestio_expense_totals_path(subvencio: 2026)
    assert_select "#whole", /8[.,]000/
    assert_select "#outside", /300/
    assert_select "#by-line th[scope=col]", 4
    get gestio_expense_totals_path(casal: 2026)
    assert_select "#whole", /8[.,]000/
    assert_select "#outside", 0
    assert_select "main", text: /Dolors/, count: 0
  end

  private

  def photo(width = 60) = Rack::Test::UploadedFile.new(draw(width, 40), "image/jpeg")

  def typed(**fields) = {total: "1100", issued_on: "2026-11-20", supplier: "Botiga de prova", description: "Gots", note: "", **fields}

  def send_receipt(receipt: photo, **fields)
    post outside_expenses_path, params: {secret: @link.secret, expense: typed(receipt:, **fields).compact}
  end

  def correct(expense, seen: expense.reload.version, **fields)
    patch outside_expense_path(id: expense), params: {secret: @link.secret, seen:, expense: typed(**fields)}
  end

  def announced(day, title)
    activity_on(day, title).tap do |activity|
      activity.update! announced_at: Time.current, phase: "details"
      activity.newest_edition("ca").publish by: nil
      activity.reload
    end
  end
end
