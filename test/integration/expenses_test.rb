require "test_helper"
require "support/sample_expenses"
require "support/query_count"

class ExpensesTest < ActionDispatch::IntegrationTest
  include QueryCount
  include SampleExpenses

  setup { sign_in members(:anna) }

  test "a photo leads to the form with the photo beside it, and sending it takes one more page" do
    post gestio_expenses_path, params: {receipt: photo}
    expense = Expense.last
    assert_redirected_to edit_gestio_expense_path(expense)

    follow_redirect!
    assert_select "img[src='#{private_file_path(expense.picture.attachment)}']"
    assert_select "a[href='#{private_file_path(expense.receipt.attachment)}']"
    assert_select "form[action='#{gestio_expense_submission_path(expense)}']" do
      assert_select "[name='expense[total]']"
      assert_select "[name='expense[tax_id]'], [name='expense[grant_line]']", 0
    end

    patch gestio_expense_submission_path(expense), params: {seen: 0, expense: typed}
    assert_redirected_to gestio_expenses_path
    follow_redirect!
    assert_select "[role=status]", /Despesa de 1.100 ¥ enviada/
    assert_select "##{ActionView::RecordIdentifier.dom_id expense}", /Gots i plats de paper · Funcionament/
  end

  test "a file that is no receipt is refused with a reason" do
    assert_no_difference -> { Expense.count } do
      post gestio_expenses_path, params: {receipt: Rack::Test::UploadedFile.new(in_file("a.txt") { File.write it, "Gots" }, "image/jpeg")}
    end
    assert_response :unprocessable_content
    assert_select "[role=alert]", /no és una foto/
  end

  test "the form shows what was read, marked, and the page that waited gets it too" do
    post gestio_expenses_path, params: {receipt: photo}
    expense = Expense.last
    get edit_gestio_expense_path(expense)
    assert_select "[data-controller=wait][data-wait-url-value='#{gestio_expense_reading_path(expense)}']"
    get gestio_expense_reading_path(expense), as: :turbo_stream
    assert_response :no_content

    perform_enqueued_jobs
    get gestio_expense_reading_path(expense), as: :turbo_stream
    fields = JSON.parse(css_select("turbo-stream template [data-fields]").sole["data-fields"])
    assert_equal ["Botiga de prova", 1_100, "2026-10-02"], fields.values_at("supplier", "total", "issued_on")

    get edit_gestio_expense_path(expense)
    assert_select "input[name='expense[supplier]'][value='Botiga de prova'][data-read]"
    assert_select "input[name='expense[issued_on]'][value='2026-10-02'][data-read]"
    assert_select "[data-fields='{}']", /Comprova el que hi ha marcat/
  end

  test "when the reading fails, the form opens empty with the photo beside it" do
    Fake::OpenRouterGateway.fail_with ApplicationGateway::Refused.new("No")
    perform_enqueued_jobs { post gestio_expenses_path, params: {receipt: photo} }
    get edit_gestio_expense_path(Expense.last)

    assert_select "#reading", /No s'ha pogut llegir el rebut/
    assert_select "input[name='expense[supplier]']:not([value])"
    assert_select "img[src^='/fitxers']"
  end

  test "without the key the form opens empty, with no word about a reading" do
    on_the_server { get edit_gestio_expense_path(draft(receipt(60, 40))) }

    assert_response :success
    assert_select "#reading *", 0
    assert_select "input[name='expense[supplier]']:not([value])"
  end

  test "the two activities nearest in date are the first to choose from, and none is chosen" do
    near = activity_on(Date.new(2026, 11, 22), "Passejada")
    other = activity_on(Date.new(2026, 11, 10), "Sopar de tardor")
    activity_on(Date.new(2026, 9, 1), "Berenar")
    expense = draft

    post gestio_expense_suggestions_path(expense), params: {expense: {issued_on: "2026-11-20", description: "Gots"}}, as: :turbo_stream
    assert_equal [near.id, other.id, "running", "adult_classes", "other"], css_select("template input[type=radio]").pluck("value")
    assert_select "template input[checked]", 0
    assert_select "template option", /Berenar/
    assert_nil expense.reload.issued_on
  end

  test "an activity from the list is the one that is saved" do
    activity = activity_on(Date.new(2026, 11, 22), "Passejada")
    expense = draft
    patch gestio_expense_submission_path(expense), params: {seen: 0, expense: typed(activity_choice: "other", other_activity: activity.id)}

    assert_equal activity, expense.reload.activity
  end

  test "what is missing is said next to its field, and what was typed stays" do
    expense = draft
    patch gestio_expense_submission_path(expense), params: {seen: 0, expense: typed(total: "", supplier: "Forn de prova").except(:activity_choice)}

    assert_response :unprocessable_content
    assert_select "#total-errors [role=alert]"
    assert_select "#activity_choice-errors [role=alert]", "Tria una activitat."
    assert_select "input[name='expense[supplier]'][value='Forn de prova']"
    assert_predicate expense.reload, :draft?
  end

  test "the treasurer sees the warnings, completes the rest and approves in one step" do
    get edit_gestio_expense_path(expenses(:cups))
    assert_select "#warnings [data-warning=no_receipt]"
    assert_select "button[formaction='#{gestio_expense_approval_path(expenses(:cups))}']", "Desa i aprova"

    patch gestio_expense_approval_path(expenses(:cups)), params: {seen: 0, expense: typed(category: "material", number: "R-1", tax: 100, issued_on: "2026-11-03")}
    assert_redirected_to gestio_expenses_path
    assert_equal ["approved", members(:anna).id, "SUBMINISTRAMENT", "R-1", 100], expenses(:cups).reload.values_at(:state, :decided_by_id, :official_type, :number, :tax)
  end

  test "one that was given back says why, and can be sent again" do
    post gestio_expense_refusal_path(expenses(:cups)), params: {seen: 0, reason: "Falta el rebut"}
    assert_redirected_to gestio_expenses_path
    follow_redirect!
    assert_select "li", /Falta el rebut/

    get edit_gestio_expense_path(expenses(:cups))
    assert_select "main p", /Anna Prova l'ha tornada: Falta el rebut/
    patch gestio_expense_submission_path(expenses(:cups)), params: {seen: 1, expense: typed}
    assert_predicate expenses(:cups).reload, :sent?
  end

  test "one is not given back for a reason of spaces" do
    post gestio_expense_refusal_path(expenses(:cups)), params: {seen: 0, reason: "  "}
    assert_response :unprocessable_content
    assert_select "[role=alert]", /Escriu el motiu/
    assert_predicate expenses(:cups).reload, :sent?
  end

  test "two people with the same expense open: the second sees what the first saved, and what they typed stays" do
    patch gestio_expense_path(expenses(:cups)), params: {seen: 0, expense: typed(supplier: "Forn de prova", issued_on: "2026-11-03")}
    assert_redirected_to edit_gestio_expense_path(expenses(:cups))

    patch gestio_expense_approval_path(expenses(:cups)), params: {seen: 0, expense: typed(supplier: "Una altra", issued_on: "2026-11-03")}
    assert_response :conflict
    assert_select "[role=alert] li", /Botiga o proveïdor: Forn de prova/
    assert_select "input[name='expense[supplier]'][value='Una altra']"
    assert_select "input[name=seen][value='1']"
    assert_equal ["sent", "Forn de prova"], expenses(:cups).reload.values_at(:state, :supplier)
  end

  test "whoever finishes the draft of another reads who began it, not me" do
    draft by: members(:bernat)
    get edit_gestio_expense_path(Expense.last)
    assert_select "label", "#{members(:bernat).name}, de la seva butxaca"
    assert_select "label", text: "Jo, de la meva butxaca", count: 0

    get edit_gestio_expense_path(expenses(:rent))
    assert_select "label", "#{members(:bernat).name}, de la seva butxaca"
    get edit_gestio_expense_path(expenses(:cups))
    assert_select "label", "Jo, de la meva butxaca"
  end

  test "the way of paying is the last one of whoever began it" do
    sent payment_method: "casal"
    get edit_gestio_expense_path(draft)
    assert_select "[name='expense[payment_method]'][value=casal][checked]"
    get edit_gestio_expense_path(draft(by: members(:bernat)).tap { expenses(:rent).update_columns(payment_method: "own_pocket") })
    assert_select "[name='expense[payment_method]'][value=own_pocket][checked]"
  end

  test "a page that comes back with an error has what was read meanwhile, and not what somebody emptied" do
    expense = read_by_assistant { draft(receipt(60, 40)) }
    empty = typed(supplier: "", total: "")
    patch gestio_expense_submission_path(expense), params: {seen: 0, expense: empty}
    assert_select "input[name='expense[supplier]'][value='Botiga de prova'][data-read]"
    assert_select "input[name='expense[issued_on]'][value='2026-11-20']:not([data-read])"

    patch gestio_expense_submission_path(expense), params: {seen: 0, reading: expense.reading_asked.id, expense: empty}
    assert_response :unprocessable_content
    assert_select "input[name='expense[supplier]']:not([data-read])"
  end

  test "after a conflict, what was read is not taken for what the other person saved" do
    expense = read_by_assistant { draft(receipt(60, 40)) }
    expense.submit seen: expense.version, **filled
    patch gestio_expense_path(expense), params: {seen: 0, expense: typed(supplier: "Una altra")}

    assert_response :conflict
    assert_equal ["Botiga o proveïdor: Botiga de prova"], css_select("[role=alert] li").map { it.text.squish }
    assert_select "input[name='expense[tax_id]'][value='T1234567890123'][data-read]"
  end

  test "a conflict on the page of whoever sends it brings what was read for the treasurer, who sees whose pocket it was" do
    expense = read_by_assistant { draft(receipt(60, 40), by: members(:bernat)) }
    expense.submit seen: expense.version, **filled
    patch gestio_expense_submission_path(expense), params: {seen: 0, reading: expense.reading_asked.id, expense: typed(payment_method: "casal", supplier: "")}

    assert_response :conflict
    assert_select "input[name='expense[tax_id]'][value='T1234567890123'][data-read]"
    assert_select "input[name='expense[supplier]']:not([data-read])"
    assert_select "[role=alert] li", "Qui ho ha pagat?: #{members(:bernat).name}, de la seva butxaca"
  end

  test "a receipt in another currency leaves the yen to the treasurer" do
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(currency: "EUR", total: 12.5)
    expense = read_by_assistant { draft(receipt(60, 40)) }
    expense.submit seen: expense.version, **filled(total: 2_100)
    get edit_gestio_expense_path(expense)

    assert_select "#reading", /El rebut és de 12,50 EUR/
    assert_select "input[name='expense[currency]'][value=EUR][data-read]"
    assert_select "input[name='expense[foreign_total]'][value='12.5'][data-read]"
    assert_select "input[name='expense[total]'][value='2100']"
  end

  test "a file or a reason that was not saved is asked for again or stays" do
    patch gestio_expense_path(expenses(:cups)), params: {seen: 0, expense: typed(supplier: "", payment_proof: photo)}
    assert_response :unprocessable_content
    assert_select "#payment_proof-errors", /Torna a triar el fitxer/

    post gestio_expense_refusal_path(expenses(:cups)), params: {seen: 7, reason: "Falta el rebut"}
    assert_response :conflict
    assert_select "textarea[name=reason]", /Falta el rebut/
  end

  test "each warning says what it has found" do
    GrantYear.beginning_in 2025
    path = draw(60, 40)
    first = sent(upload(path), issued_on: Date.new(2026, 10, 2))
    expense = sent(upload(path), issued_on: Date.new(2026, 10, 2))
    expense.correct by: members(:anna), seen: expense.version, grant_year_id: GrantYear.beginning_in(2025).id
    get edit_gestio_expense_path(expense)

    assert_select "[data-warning=outside_period]", /2\/10\/2026 és fora de l'any 2025-26/
    assert_select "[data-warning=overcharged]", /S'hi carreguen 2.200 ¥ i el rebut és de 1.100 ¥/
    assert_select "[data-warning=duplicate] a[href='#{edit_gestio_expense_path(first)}']", "Botiga de prova (per aprovar)"
  end

  test "an activity from long before the receipt is still the one chosen" do
    activity = activity_on(Date.new(2025, 9, 1), "Berenar")
    get edit_gestio_expense_path(sent(activity_choice: activity.id))

    assert_select "[name='expense[activity_choice]'][value=other][checked]"
    assert_select "option[value='#{activity.id}'][selected]"
  end

  test "the proof of a payment is a private file of the expense" do
    patch gestio_expense_path(expenses(:rent)), params: {seen: 0, expense: {payment_proof: photo}}
    assert_predicate expenses(:rent).reload, :approved?
    follow_redirect!
    assert_select "a[href='#{private_file_path(expenses(:rent).payment_proof.attachment)}']", "Obre el comprovant"

    patch gestio_expense_path(expenses(:rent)), params: {seen: 1, expense: {payment_proof: Rack::Test::UploadedFile.new(in_file("a.txt") { File.write it, "Gots" }, "image/jpeg")}}
    assert_response :unprocessable_content
    assert_select "#payment_proof-errors [role=alert]", /no és una foto/
  end

  test "a change in an approved expense says that it has to be approved again" do
    patch gestio_expense_path(expenses(:rent)), params: {seen: 0, expense: {total: 9_000}}
    follow_redirect!
    assert_select "[role=status]", /s'ha de tornar a aprovar/
    assert_predicate expenses(:rent).reload, :sent?
  end

  test "another receipt takes the place of the first" do
    expense = sent(receipt(60, 40))
    patch gestio_expense_receipt_path(expense), params: {seen: expense.version, receipt: photo(50)}

    assert_redirected_to edit_gestio_expense_path(expense)
    assert_equal [50, 40], Vips::Image.new_from_buffer(expense.reload.receipt.download, "").size
  end

  test "on the page only the receipt changes, with what depends on it, or the reason why it did not" do
    expense = approved(receipt(60, 40), number: "R-1")
    replace = ->(seen, file) { patch gestio_expense_receipt_path(expense), params: {seen:, receipt: file}, as: :turbo_stream }

    replace.call(expense.version, Rack::Test::UploadedFile.new(in_file("a.txt") { File.write it, "Gots" }, "image/jpeg"))
    assert_response :unprocessable_content
    assert_equal ["receipt"], css_select("turbo-stream").pluck("target")
    assert_select "turbo-stream template [role=alert]", /no és una foto/

    replace.call(expense.version, photo(50))
    assert_response :success
    assert_equal ["receipt", "reading", "input[name=seen]", "main > h1", "state", "buttons"], css_select("turbo-stream").map { it["target"] || it["targets"] }
    assert_select "turbo-stream[target=receipt] img[src='#{private_file_path(expense.reload.picture.attachment)}']"
    assert_select "turbo-stream[targets='input[name=seen]'] input[value='#{expense.version}']"
    assert_select "turbo-stream[target=buttons] button", "Desa i aprova"
    assert_select "turbo-stream", /Despesa per aprovar/

    replace.call(expense.version - 1, photo(70))
    assert_response :conflict
    assert_select "turbo-stream template [role=alert]", /No s'ha canviat el rebut/
    assert_equal 50, Vips::Image.new_from_buffer(expense.reload.receipt.download, "").width
  end

  test "a draft is deleted with its receipt, and one that was sent is not" do
    expense = draft(receipt(60, 40))
    get edit_gestio_expense_path(expense)
    assert_select "form:has([name=_method][value=delete]) [name=seen][value='0']"
    assert_difference -> { ActiveStorage::Attachment.count }, -2 do
      delete gestio_expense_path(expense), params: {seen: 0}
    end
    delete gestio_expense_path(expenses(:cups)), params: {seen: 0}
    assert Expense.exists?(expenses(:cups).id)
    assert_not Expense.exists?(expense.id)
  end

  test "the totals of a year of the grant and of the Casal, with the warnings of each expense" do
    get gestio_expense_totals_path
    assert_select "h1", "Despeses de l'any 2026-27 de la subvenció"
    assert_select "#whole", "8.000 ¥"
    assert_select "#waiting", /1.100 ¥/
    assert_select "#by-line tr", /L3 · Català\s+8.000 ¥\s+8.000 ¥/
    assert_select "##{ActionView::RecordIdentifier.dom_id expenses(:rent)}", /Falta el rebut/

    get gestio_expense_totals_path(casal: 2026)
    assert_select "h1", "Despeses de l'any 2026-27 del Casal"
    assert_select "#by-activity"
    assert_select "#by-line", 0
    approved total: 300, issued_on: Date.new(2026, 9, 30)
    get gestio_expense_totals_path(subvencio: 2025)
    assert_select "h1", "Despeses de l'any 2025-26 de la subvenció"
    assert_select "#whole", "300 ¥"
    sent total: 40, issued_on: Date.new(2026, 3, 31)
    get gestio_expense_totals_path(casal: 2025)
    assert_select "#waiting", /40 ¥/
    get gestio_expense_totals_path(subvencio: 1999)
    assert_response :not_found
    get gestio_expense_totals_path(casal: 1999)
    assert_response :not_found
  end

  test "the lists ask the database as often for ten as for two" do
    counts = [2, 8].map do |more|
      more.times { approved receipt(60 + it, 40 + more), total: 100 + it }
      more.times { sent total: 300 + it }
      [gestio_expenses_path, gestio_expense_totals_path].map { |path| queries { get path } }
    end
    assert_equal counts.first, counts.last
  end

  test "nothing of an expense reaches the log, and nobody stores its page" do
    logged = everything_logged do
      expense = draft
      patch gestio_expense_submission_path(expense), params: {seen: 0, expense: typed(supplier: "Botiga secreta")}
      post gestio_expense_suggestions_path(expense), params: {expense: {issued_on: "2026-11-20", description: "Gots secrets"}}, as: :turbo_stream
      post gestio_expense_refusal_path(expense), params: {seen: 1, reason: "Motiu secret"}
      post gestio_expenses_path, params: {receipt: photo(name: "secret.jpg")}
    end
    assert_includes logged, "Parameters"
    assert_no_match(/secret/i, logged.gsub("secret_", ""))
    get edit_gestio_expense_path(Expense.last)
    assert_equal "no-store", response.headers["cache-control"]
  end

  test "the rate of a grant year is kept with its option" do
    save_rate rate: "182.831843", rate_option: "b) Mitjana del període"
    assert_equal [BigDecimal("182.831843"), "b) Mitjana del període"], grant_years(:year_2026).reload.values_at(:rate, :rate_option)

    save_rate rate: "0", rate_option: "c) Una altra"
    assert_response :unprocessable_content
    assert_select "[id^=rate_errors] [role=alert]"
    assert_select "input[name='grant_year[rate_option]'][value='c) Una altra']"
  end

  test "of two members who save the rate of a year at the same time, the second sees that of the first" do
    get gestio_grant_years_path
    old = settings_read
    save_rate rate: "182.831843", rate_option: "b) Mitjana del període"
    save_rate rate: "170", rate_option: "a) Del dia", read: old

    assert_response :unprocessable_content
    assert_equal BigDecimal("182.831843"), grant_years(:year_2026).reload.rate
    assert_equal({"Iens per euro:" => "182.831843", "Opció del tipus de canvi:" => "b) Mitjana del període"}, css_select("[role=alert] dl > div").to_h { [it.at("dt").text, it.at("dd").text] })
    assert_select "input[name='grant_year[rate]'][value='170']"

    save_rate rate: "170", rate_option: "a) Del dia", read: settings_read
    assert_equal 170, grant_years(:year_2026).reload.rate
  end

  test "an expense whose grant year was emptied asks for one" do
    patch gestio_expense_path(expenses(:cups)), params: {seen: 0, expense: typed(issued_on: "2026-11-03", grant_year_id: "")}

    assert_response :unprocessable_content
    assert_select "#grant_year_id-errors [role=alert]", "Tria l'any de la subvenció."
    assert_select "select[name='expense[grant_year_id]'] option:first-child[value='']"
    assert_equal grant_years(:year_2026), expenses(:cups).reload.grant_year
  end

  private

  def settings_read = css_select("form input[name=settings_read]").sole["value"]

  def save_rate(read: nil, **grant_year)
    read ||= get(gestio_grant_years_path) && settings_read
    patch gestio_grant_year_path(grant_years(:year_2026)), params: {settings_read: read, grant_year:}
  end

  def typed(**) = filled(**).tap { it[:issued_on] = it[:issued_on].to_s }

  def photo(width = 60, name: "rebut.jpg") = Rack::Test::UploadedFile.new(draw(width, 40), "image/jpeg", original_filename: name)

  def everything_logged
    output = StringIO.new
    logger = ActiveSupport::Logger.new(output, level: :info)
    before = [ActionController::Base.logger, Rails.logger]
    ActionController::Base.logger = Rails.logger = logger
    yield
    output.string
  ensure
    ActionController::Base.logger, Rails.logger = before
  end
end
