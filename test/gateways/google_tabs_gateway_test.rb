require "test_helper"

class GoogleTabsGatewayTest < ActiveSupport::TestCase
  ACCOUNT = {client_email: "platform@example.com", private_key: OpenSSL::PKey::RSA.new(2048).to_pem}.to_json
  SHEET = "https://sheets.googleapis.com/v4/spreadsheets/abc"
  DOCUMENT = "https://docs.googleapis.com/v1/documents/abc"

  setup { stub_request(:post, "https://oauth2.googleapis.com/token").to_return body: {access_token: "token"}.to_json }

  test "the tabs of a spreadsheet come by name, without the cells, and without those that hold a chart" do
    sheets = [{title: "Pressupost", sheetType: "GRID"}, {sheetId: 7, title: "Convidats", sheetType: "GRID", hidden: true}, {sheetId: 9, title: "Gràfic", sheetType: "OBJECT"}]
    stub_request(:get, SHEET).with(query: {fields: "properties.title,sheets.properties(sheetId,title,sheetType,hidden)"}, headers: {"Authorization" => "Bearer token"})
      .to_return(body: {properties: {title: "Sopar"}, sheets: sheets.map { {properties: it} }}.to_json)

    listing = google { it.list "spreadsheet", "abc" }
    assert_equal ["Sopar", [["0", "Pressupost", false], ["7", "Convidats", true]]], [listing.name, listing.tabs.map { it.to_h.values }]
  end

  test "of a spreadsheet only the tabs that are asked for leave Google" do
    read = stub_request(:post, "#{SHEET}/values:batchGetByDataFilter").with(body: {dataFilters: [{gridRange: {sheetId: 0}}, {gridRange: {sheetId: 7}}]})
      .to_return(body: {valueRanges: [
        {valueRange: {values: [["Local", "", "20.000 ¥"], [], ["", ""], ["Menjar\ni beure", "450"]]}, dataFilters: [{gridRange: {}}]},
        {valueRange: {range: "Buida!A1:Z1000"}, dataFilters: [{gridRange: {sheetId: 7}}]}
      ]}.to_json)

    assert_equal({"0" => "Local |  | 20.000 ¥\nMenjar i beure | 450", "7" => ""}, google { it.read "spreadsheet", "abc", %w[0 7] })
    assert_requested read, times: 1
  end

  test "the tabs of a document come with those inside them, and their texts only when they are asked for" do
    names = {title: "Manual", tabs: [{tabProperties: {tabId: "t.0", title: "Tasques"}, childTabs: [{tabProperties: {tabId: "t.1", title: "Convidats"}}]}]}
    stub_request(:get, DOCUMENT).with(query: {fields: GoogleTabsGateway::TABS_OF_DOCUMENT}).to_return(body: names.to_json)
    assert_no_match(/documentTab|body/, GoogleTabsGateway::TABS_OF_DOCUMENT)
    listing = google { it.list "document", "abc" }
    assert_equal ["Manual", [["t.0", "Tasques"], ["t.1", "Convidats"]]], [listing.name, listing.tabs.map { [it.id, it.title] }]

    paragraph = ->(*texts) { {paragraph: {elements: texts.map { {textRun: {content: it}} }}} }
    chips = {paragraph: {elements: [{dateElement: {dateElementProperties: {displayText: "3 d'oct."}}}, {textRun: {content: ": "}}, {richLink: {richLinkProperties: {title: "Llista"}}}, {person: {personProperties: {name: "Persona Inventada"}}}, {textRun: {content: "\n"}}]}}
    tasks = [{sectionBreak: {}}, chips, paragraph["Reservar ", "el local\n"], paragraph["\n"], {table: {tableRows: [{tableCells: [{content: [paragraph["Pa\n"]]}, {content: [paragraph["3 kg\n"]]}]}]}}]
    full = {tabs: [{tabProperties: {tabId: "t.0"}, documentTab: {body: {content: tasks}}, childTabs: [{tabProperties: {tabId: "t.1"}, documentTab: {body: {content: [paragraph["Persona Inventada\n"]]}}}]}]}
    stub_request(:get, DOCUMENT).with(query: {includeTabsContent: true}).to_return(body: full.to_json)
    assert_equal({"t.0" => "3 d'oct.: Llista\nReservar el local\nPa | 3 kg"}, google { it.read "document", "abc", ["t.0"] })
  end

  test "a file that Google does not open is refused with what a member can do about it" do
    off = {error: {code: 403, status: "PERMISSION_DENIED", details: [{reason: "SERVICE_DISABLED"}]}}
    {[404, {error: {status: "NOT_FOUND"}}] => /no està compartit/, [403, {error: {status: "PERMISSION_DENIED"}}] => /no està compartit/, [403, off] => /sheets.googleapis.com/, [400, {error: {status: "FAILED_PRECONDITION"}}] => /Excel/}.each do |(status, body), words|
      stub_request(:get, /#{SHEET}/o).to_return(status:, body: body.to_json)
      assert_match words, assert_raises(ApplicationGateway::Refused) { google { it.list "spreadsheet", "abc" } }.message
    end
    stub_request(:get, /#{SHEET}/o).to_return(status: 403, body: {error: {errors: [{reason: "rateLimitExceeded"}]}}.to_json)
    assert_raises(ApplicationGateway::Unavailable) { google { it.list "spreadsheet", "abc" } }
  end

  test "a key that Google does not accept is not taken for a file that it cannot read" do
    stub_request(:post, "https://oauth2.googleapis.com/token").to_return status: 400, body: {error: "invalid_grant", error_description: "Invalid JWT Signature."}.to_json
    assert_match(/Invalid JWT Signature/, assert_raises(ApplicationGateway::Refused) { google { it.list "spreadsheet", "abc" } }.message)
  end

  test "it says which address a file is shared with" do
    assert_equal "platform@example.com", google(&:account)
  end

  private

  def google(&) = on_the_server(google_service_account: ACCOUNT) { yield GoogleTabsGateway.current(part: nil) }
end
