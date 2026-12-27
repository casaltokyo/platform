# The tabs of a spreadsheet or a document of Google, each read by itself, because one file often holds both the
# plan of an activity and the list of its guests. The file must be shared with the service account.
class GoogleTabsGateway < GoogleGateway
  SHEETS = "https://sheets.googleapis.com/v4/spreadsheets"
  DOCUMENTS = "https://docs.googleapis.com/v1/documents"

  TAB = "tabProperties(tabId,title)"
  # Without the texts. Google nests tabs in three levels at most.
  TABS_OF_DOCUMENT = "title,tabs(#{TAB},childTabs(#{TAB},childTabs(#{TAB})))"
  TABS_OF_SPREADSHEET = "properties.title,sheets.properties(sheetId,title,sheetType,hidden)"

  # Where a piece of a paragraph keeps what a reader sees. A person who is mentioned is left out on purpose.
  WORDS = [%w[textRun content], %w[dateElement dateElementProperties displayText], %w[richLink richLinkProperties title]]

  self.scope = GoogleDriveGateway.scope

  Tab = Data.define(:id, :title, :hidden)
  Listing = Data.define(:name, :tabs)

  def account = JSON.parse(ServiceKeys[:google_service_account]).fetch("client_email")

  # Only the names.
  def list(kind, id)
    case kind
    when "spreadsheet"
      file = ask(get(SHEETS, id, fields: TABS_OF_SPREADSHEET))
      sheets = file.fetch("sheets").pluck("properties").select { it["sheetType"] == "GRID" }
      Listing.new(name: file.dig("properties", "title"), tabs: sheets.map { Tab.new(id: number_of(it), title: it["title"], hidden: !!it["hidden"]) })
    when "document"
      file = ask(get(DOCUMENTS, id, fields: TABS_OF_DOCUMENT))
      Listing.new(name: file["title"], tabs: tabs_in(file["tabs"]).map { it["tabProperties"] }.map { Tab.new(id: it["tabId"], title: it["title"], hidden: false) })
    end
  end

  # The text of each of these tabs, by its identifier. Google gives a document only whole: what is in its other
  # tabs goes no further than this method.
  def read(kind, id, tabs)
    texts = case kind
    when "spreadsheet"
      ranges = ask(json_request(URI("#{SHEETS}/#{id}/values:batchGetByDataFilter"), {dataFilters: tabs.map { {gridRange: {sheetId: Integer(it)}} }})).fetch("valueRanges")
      ranges.to_h { [number_of(it["dataFilters"].sole["gridRange"]), rows_in_words(it.dig("valueRange", "values"))] }
    when "document"
      tabs_in(ask(get(DOCUMENTS, id, includeTabsContent: true))["tabs"]).to_h { [it.dig("tabProperties", "tabId"), content_in_words(it.dig("documentTab", "body", "content"))] }
    end
    texts.slice(*tabs)
  end

  private

  def ask(request) = JSON.parse(exchange_as_account(request).body)

  def get(base, id, **query) = Net::HTTP::Get.new(URI("#{base}/#{id}?#{query.to_query}"))

  # Google leaves a 0 out, and the first tab of many files has that number.
  def number_of(sheet) = sheet["sheetId"].to_i.to_s

  def tabs_in(tabs) = tabs.to_a.flat_map { [it, *tabs_in(it["childTabs"])] }

  def rows_in_words(rows) = rows.to_a.map { |cells| cells.map { it.to_s.squish }.join(" | ") }.reject { it.delete("| ").empty? }.join("\n")

  def content_in_words(content)
    content.to_a.filter_map { |piece|
      if piece["paragraph"]
        piece["paragraph"]["elements"].to_a.filter_map { |element| WORDS.filter_map { element.dig(*it) }.first }.join.strip.presence
      elsif piece["table"]
        rows_in_words(piece["table"]["tableRows"].map { |row| row["tableCells"].map { content_in_words it["content"] } }).presence
      end
    }.join("\n")
  end

  def failure_in(response, host)
    return super if temporary?(response) || host == TOKEN_URI.host

    error = error_in(response)
    case response.code
    when "400" then Refused.because(:google_other_file)
    when "403", "404" then Refused.because((error[:details].to_a.any? { it[:reason] == "SERVICE_DISABLED" }) ? :google_service_off : :google_not_shared, host:)
    else super
    end
  end
end
