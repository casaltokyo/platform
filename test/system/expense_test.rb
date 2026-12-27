require "application_system_test_case"
require "support/sample_expenses"

class ExpenseTest < ApplicationSystemTestCase
  include SampleExpenses

  setup do
    @walk = activity_on(Date.new(2026, 10, 4), "Passejada")
    page.current_window.resize_to 390, 844
    sign_in members(:anna)
  end

  teardown { page.current_window.resize_to 1280, 900 }

  test "from the photo to sent, with what the assistant read" do
    take_photo
    assert_text "S'està llegint el rebut"
    choose "El Casal, amb la targeta o per transferència"
    fill_in "Botiga o proveïdor", with: "Forn de prova"
    perform_enqueued_jobs

    assert_text "Comprova el que hi ha marcat", wait: 8
    assert_field "Total (¥)", with: "1100"
    assert_field "Data del rebut", with: "2026-10-02"
    assert_field "Botiga o proveïdor", with: "Forn de prova"
    assert_selector "fieldset label", text: "Passejada (4/10/2026)"
    assert_no_checked_field "Passejada (4/10/2026)"
    assert_text "Llegit del rebut. Comprova-ho.", count: 3

    fill_in "Total (¥)", with: "1200"
    assert_text "Llegit del rebut. Comprova-ho.", count: 2
    choose "Passejada (4/10/2026)"
    click_on "Envia"
    assert_text "Despesa de 1.200 ¥ enviada"
    assert_equal ["sent", 1_200, @walk.id, "casal", "Forn de prova"], Expense.last.values_at(:state, :total, :activity_id, :payment_method, :supplier)
  end

  test "an activity that was chosen before the receipt is read stays chosen" do
    take_photo
    assert_text "S'està llegint el rebut"
    choose "Classes d'adults"
    perform_enqueued_jobs

    assert_text "Comprova el que hi ha marcat", wait: 8
    assert_field "Total (¥)", with: "1100"
    assert_checked_field "Classes d'adults"
  end

  test "another photo leaves the currency that was saved, with its total or without it" do
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(currency: "USD", total: 12.5)
    {12 => ["EUR", "12.0"], nil => ["EUR", ""]}.each do |foreign_total, shown|
      expense = sent
      expense.correct(by: members(:anna), seen: expense.version, foreign_total:, currency: "EUR")
      expense.replace_receipt Expense::Arrival.new(receipt(60, 40)), by: members(:anna), seen: expense.version
      visit edit_gestio_expense_path(expense)
      assert_text "S'està llegint el rebut"
      perform_enqueued_jobs

      assert_field "Número del rebut", with: "R-0042", wait: 8
      assert_equal shown, [find_field("Moneda del rebut").value, find_field("Total en la moneda del rebut").value]
    end
  end

  test "another photo keeps what somebody typed, and takes away what was read in the first" do
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(several_receipts: true)
    expense = nil
    perform_enqueued_jobs { expense = sent(receipt(600, 400), supplier: "Forn de prova") }
    page.current_window.resize_to 1280, 900
    visit edit_gestio_expense_path(expense)
    assert_field "Número del rebut", with: "R-0042"
    assert_checked_field "Hi ha més d'un rebut en aquesta despesa"
    fill_in "Botiga o proveïdor", with: "Forn nou"
    fill_in "Observacions", with: "Per a la reunió"
    fill_in "Impost de consum inclòs (¥)", with: "80"

    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(number: nil, tax: 55, registration_number: "T9876543210987")
    attach_file "Canvia el rebut", draw(500, 400), make_visible: true
    assert_text "S'ha canviat el rebut."
    assert_field "Número del rebut", with: ""
    assert_no_checked_field "Hi ha més d'un rebut en aquesta despesa"
    perform_enqueued_jobs
    assert_field "Número fiscal del proveïdor", with: "T9876543210987", wait: 8
    {"Botiga o proveïdor" => "Forn nou", "Observacions" => "Per a la reunió", "Impost de consum inclòs (¥)" => "80"}.each { |label, with| assert_field label, with: }

    click_on "Desa i aprova"
    assert_text "Despesa de 1.100 ¥ aprovada"
    assert_equal ["approved", "Forn nou", "Per a la reunió", 80], expense.reload.values_at(:state, :supplier, :note, :tax)
  end

  test "another photo that is read before the page hears of it fills in the form too" do
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(number: "R-1")
    expense = nil
    perform_enqueued_jobs { expense = sent(receipt(600, 400)) }
    page.current_window.resize_to 1280, 900
    visit edit_gestio_expense_path(expense)
    assert_field "Número del rebut", with: "R-1"

    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(number: "R-2")
    perform_enqueued_jobs do
      attach_file "Canvia el rebut", draw(500, 400), make_visible: true
      assert_text "S'ha canviat el rebut."
    end
    assert_field "Número del rebut", with: "R-2"
    assert_field "Número fiscal del proveïdor", with: "T1234567890123"
  end

  test "another photo never leaves an amount that somebody wrote without its currency" do
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(currency: "USD", total: 12.5)
    page.current_window.resize_to 1280, 900
    {
      {"Total en la moneda del rebut" => "13"} => ["USD", "13"],
      {"Moneda del rebut" => "EUR"} => ["EUR", ""],
      {"Total en la moneda del rebut" => ""} => ["", ""],
      {} => ["", ""]
    }.each do |typed, left|
      expense = nil
      perform_enqueued_jobs { expense = sent(receipt(600, 400)) }
      visit edit_gestio_expense_path(expense)
      assert_field "Moneda del rebut", with: "USD"
      assert_field "Total en la moneda del rebut", with: "12.5"
      # With the keys, because the driver empties a field without the event of somebody who writes.
      typed.each { |label, with| find_field(label).send_keys [:control, "a"], :backspace, with }

      attach_file "Canvia el rebut", draw(500, 400), make_visible: true
      assert_text "S'ha canviat el rebut."
      assert_field "Número del rebut", with: ""
      assert_equal left, [find_field("Moneda del rebut").value, find_field("Total en la moneda del rebut").value], typed
    end
  end

  test "another photo keeps the mark of several receipts that a person set before the first was read" do
    Fake::OpenRouterGateway.answers["receipt_reading"] = answer(several_receipts: true)
    page.current_window.resize_to 1280, 900
    visit edit_gestio_expense_path(sent(receipt(600, 400)))
    assert_text "S'està llegint el rebut"
    check "Hi ha més d'un rebut en aquesta despesa"
    perform_enqueued_jobs
    assert_field "Número del rebut", with: "R-0042", wait: 8

    attach_file "Canvia el rebut", draw(500, 400), make_visible: true
    assert_text "S'ha canviat el rebut."
    assert_field "Número del rebut", with: ""
    assert_checked_field "Hi ha més d'un rebut en aquesta despesa"
  end

  test "of two dates in a row, the activities are those of the last" do
    activity_on(Date.new(2026, 7, 4), "Berenar")
    visit edit_gestio_expense_path(draft)
    # The answer about the first date arrives after the one about the second.
    execute_script <<~JS
      const send = window.fetch
      let slow = 1
      window.fetch = async (...request) => {
        const mine = slow--
        const response = await send(...request)
        if (mine > 0) await new Promise(resolve => setTimeout(resolve, 1500))
        document.body.dataset.answers = Number(document.body.dataset.answers || 0) + 1
        return response
      }
    JS
    fill_in "Data del rebut", with: Date.new(2026, 7, 3)
    execute_script "document.querySelector(\"[name='expense[issued_on]']\").value = '2026-10-03'"
    find_field("Data del rebut").execute_script("this.dispatchEvent(new Event('change', { bubbles: true }))")
    assert_selector "fieldset label", text: "Passejada (4/10/2026)"
    assert_no_selector "fieldset label", text: "Berenar (4/7/2026)"
    sleep 2
    assert_no_selector "fieldset label", text: "Berenar (4/7/2026)"
  end

  test "when the assistant fails, the form is empty and a person fills it" do
    Fake::OpenRouterGateway.fail_with ApplicationGateway::Refused.new("No")
    take_photo
    assert_text "S'està llegint el rebut"
    perform_enqueued_jobs
    assert_text "No s'ha pogut llegir el rebut", wait: 8

    fill_in "Total (¥)", with: "500"
    click_on "Avui"
    assert_field "Data del rebut", with: "2026-12-01"
    fill_in "Data del rebut", with: Date.new(2026, 10, 5)
    fill_in "Botiga o proveïdor", with: "Forn de prova"
    fill_in "Què s'ha comprat?", with: "Coques"
    choose "Jo, de la meva butxaca"
    choose "Funcionament del Casal"
    click_on "Envia"
    assert_text "Despesa de 500 ¥ enviada"
  end

  test "another activity is chosen from the list, which shows only then" do
    visit edit_gestio_expense_path(draft)
    assert_field "Total (¥)"
    assert_no_select "Una altra activitat"
    choose "Una altra activitat"
    assert_select "Una altra activitat", with_options: ["Passejada (4/10/2026)"]
  end

  test "a form that does not leave says so and keeps what was typed" do
    visit edit_gestio_expense_path(draft)
    fill_in "Botiga o proveïdor", with: "Forn de prova"
    fill_in "Total (¥)", with: "500"
    fill_in "Data del rebut", with: Date.new(2026, 11, 5)
    fill_in "Què s'ha comprat?", with: "Coques"
    choose "Jo, de la meva butxaca"
    choose "Funcionament del Casal"
    without_connection { click_on "Envia" and assert_text "No s'ha enviat. Comprova la connexió" }

    assert_field "Botiga o proveïdor", with: "Forn de prova"
    click_on "Envia"
    assert_text "Despesa de 500 ¥ enviada"
  end

  test "the treasurer approves with the photo at the side" do
    expense = sent(receipt(600, 400), issued_on: Date.new(2026, 10, 4), activity_choice: @walk.id)
    page.current_window.resize_to 1280, 900
    visit gestio_expenses_path
    within("##{dom_id expense}") { click_on "Botiga de prova" }
    assert_text "No hi ha el número del rebut ni el número fiscal"
    fill_in "Número del rebut", with: "R-9"
    select "Material", from: "Tipus de despesa"
    click_on "Desa i aprova"

    assert_text "Despesa de 1.100 ¥ aprovada"
    assert_equal ["approved", "R-9", "SUBMINISTRAMENT"], expense.reload.values_at(:state, :number, :official_type)
  end

  private

  def dom_id(...) = ActionView::RecordIdentifier.dom_id(...)

  def take_photo
    visit gestio_expenses_path
    attach_file "Fes una foto del rebut", draw(600, 400), make_visible: true
  end

  def without_connection
    browser = page.driver.browser
    browser.network_conditions = {offline: true, latency: 0, throughput: 0}
    yield
  ensure
    browser.delete_network_conditions
  end
end
