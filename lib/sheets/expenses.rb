# Brings the expenses from the first day of the grant year 2025-26. Those of that year come from the lists that were
# sent to the Generalitat, one for each line of the grant, because many costs were never in the form. The answers to
# the form only say there who paid, and which file is the receipt. From the next year on, each answer is an expense
# that waits for the treasurer, as any other.
#
# Nobody is told, and the assistant reads nothing: see ask_for_readings.
class Sheets::Expenses
  Stopped = Wix::Counted::Stopped

  SOURCE = "expenses"
  FIRST_DAY = Date.new(2025, 10, 1)
  # The lists are of the grant year before this day, and what the form says is imported from it on.
  FORM_FROM = Date.new(2026, 10, 1)

  CATEGORIES = {"food" => /\Amenjar/i, "material" => /\Amaterial/i, "fees" => /\Ahonoraris/i, "venue" => /\Alloguer.*espai/i, "equipment" => /\Alloguer.*equip/i, "transport" => /\Atransport/i,
                "it" => /inform[aà]tic/i, "promotion" => /\Apromoci/i, "roses" => /\Aroses/i, "taxes" => /\A(tribut|impost)/i, "facility_fee" => /facility/i}
  PURPOSES = {"running" => /funcionament/i, "adult_classes" => /adults?\b/i}
  # The lists of the form give each activity the number of its line of the grant.
  LINE_BEFORE_NAME = /\A\(\d\)\s*/
  FARTHEST = 6.months

  # One to create: what it says, where it was, and the links or names of its files.
  Entry = Data.define(:id, :digest, :table, :number, :files, :fields)

  # For the expenses that came from the form. The treasurer then confirms what was read, as with any other receipt.
  def self.ask_for_readings
    waiting = Expense.sent.where(id: ImportedRecord.where(source: SOURCE).select(:record_id)).where.missing(:proposals)
    waiting.select { it.receipt.attached? }.each(&:read_receipt).count { it.proposals.any? }
  end

  def initialize(folder:, test_data: false, say: ->(_) {}, **)
    @folder, @test_data, @say = folder, test_data, say
    @counts = Hash.new(0)
    # What a person has to correct, by file and column, so that they see it all at once.
    @wrong = Hash.new { |all, place| all[place] = [] }
  end

  def run
    @known = ImportedRecord.where(source: SOURCE).index_by(&:outside_id)
    compare_totals
    entries = [*of_lists, *of_form]
    stop_if_wrong
    Dir.mktmpdir do |place|
      files = entries.to_h { [it.id, fetch(it, Pathname(place))] }
      stop_if_wrong
      EdgeTags.set(importing: true) { ApplicationRecord.transaction { entries.each { create it, files.fetch(it.id) } } }
    end
    @counts
  end

  private

  def compare_totals
    lists = {**@folder.expense_lists, "form" => @folder.expense_form}.reject { |_, rows| rows.empty? }
    totals = @folder.expense_totals.index_by { it["list"] }
    totals.except(*lists.keys).each do |name, total|
      raise Stopped, "expenses/totals.tsv says that #{name} has #{total.yen("lines") || "some"} lines, and expenses/#{name}.tsv is missing or empty" unless total.yen("lines") == 0
    end
    lists.each do |name, rows|
      total = totals[name] or raise Stopped, "expenses/totals.tsv does not say how many lines #{name} has"
      right = {"lines" => rows.size}
      right["charged_to_grant"] = rows.sum { it.yen("charged_to_grant") || it.stop("charged_to_grant") } unless name == "form"
      right.each do |what, number|
        raise Stopped, "expenses/#{name}.tsv has #{number} as its #{what}, and totals.tsv says #{total.yen(what)}" unless total.yen(what) == number
      end
      @counts[:"lines_of_#{name}"] = rows.size
    end
  end

  def of_lists
    @folder.expense_lists.flat_map do |line, rows|
      without_receipt = []
      entries = rows.filter_map do |row|
        date = row.date("issued_on") || row.stop("issued_on")
        next out if date < FIRST_DAY

        answer = answers_of_lines[row]
        used << answer if answer
        files = files_in(row) || (answer && files_in(answer)) || []
        without_receipt << row.number if files.empty?
        next if seen? "#{line} #{row.number}", row

        entry "#{line} #{row.number}", row, files, issued_on: date, grant_line: line, of_lists: true, state: "approved", decided_at: Time.current, decided_by: treasurer,
          submitted_by: (answer ? member_of(answer) : treasurer), submitted_at: date.in_time_zone, payment_method: owed_still?(answer) ? "own_pocket" : "casal", **in_list(row), **activity_of(row, date, near: FIRST_DAY...FORM_FROM)
      end
      @counts[:"lines_of_#{line}_without_receipt"] = without_receipt.join(", ") if without_receipt.any?
      entries
    end
  end

  def in_list(row)
    {number: row["number"], paid_on: row.date("paid_on"), supplier: row["supplier"] || row.stop("supplier"), tax_id: row["tax_id"], description: row["description"] || row.stop("description"), note: row["note"],
     budget_line: row["budget_line"], total: row.yen("total") || row.stop("total"), tax: row.yen("tax"), charged_to_activity: row.yen("charged_to_activity"), charged_to_grant: row.yen("charged_to_grant"),
     charged_to_other_grant: row.yen("charged_to_other_grant"), other_grant: row["other_grant"], official_type: row["official_type"] && (row["official_type"].upcase.presence_in(Expense::OFFICIAL_TYPES) || row.stop("official_type"))}
  end

  def of_form
    not_in_lists = []
    entries = answers.reject { used.include? it }.filter_map do |answer|
      date = answer.date("issued_on")
      next (not_in_lists << answer.number) && nil if date < FORM_FROM

      next if seen? "form #{answer["when"]}", answer

      entry "form #{answer["when"]}", answer, files_in(answer) || [], issued_on: date, state: "sent", submitted_by: member_of(answer), submitted_at: answer.date("when").in_time_zone, payment_method: owed_still?(answer) ? "own_pocket" : "casal",
        supplier: answer["supplier"] || answer.stop("supplier"), description: answer["description"] || answer.stop("description"), note: answer["note"], total: answer.yen("total") || answer.stop("total"),
        category: CATEGORIES.find { |_, words| answer["category"]&.match? words }&.first, **activity_of(answer, date, near: date.ago(FARTHEST).to_date..date.since(FARTHEST).to_date)
    end
    @counts[:lines_of_form_in_no_list] = not_in_lists.join(", ") if not_in_lists.any?
    entries
  end

  # The older ones can say anything, so nothing else of them is read.
  def answers
    @_answers ||= @folder.expense_form.reject do |answer|
      old = (answer.date("when") || answer.stop("when")) < FIRST_DAY || (answer.date("issued_on") || answer.stop("issued_on")) < FIRST_DAY
      out if old
      old
    end.tap { |all| raise Stopped, "expenses/form.tsv has one time twice" if all.map { it["when"] }.uniq! }
  end

  def used = @_used ||= Set.new

  def out = (@counts[:lines_out_too_old] += 1) && nil

  # Two receipts can have one date and amount, and one receipt can be in several lines. Of several lines, those that
  # name the same shop are the ones.
  def answers_of_lines
    @_answers_of_lines ||= @folder.expense_lists.values.flatten.group_by { answer_about it }.except(nil).each_with_object({}) do |(answer, rows), all|
      rows = rows.select { same_shop? it, answer }.presence || rows if rows.many?
      stop_if_owed_more_than_paid answer, rows
      rows.each { all[it] = answer }
    end
  end

  # The one with that date and amount. Of several, the one that names the same shop.
  def answer_about(row)
    same = answers.select { it.date("issued_on") == row.date("issued_on") && it.yen("total") == row.yen("total") }
    same = same.select { same_shop? row, it } if same.many?
    same.first if same.one?
  end

  def same_shop?(row, answer) = words_of(answer["supplier"]).intersect?(words_of(row["supplier"]))

  def stop_if_owed_more_than_paid(answer, rows)
    return if rows.one? || !owed_still?(answer)
    return if rows.sum { it.yen("charged_to_activity") || it.yen("total") } <= answer.yen("total")

    raise Stopped, "form.tsv has in line #{answer.number} what somebody is still owed, and #{rows.map { "#{it.table.name} line #{it.number}" }.join(", ")} together would pay more. Write in charged_to_activity how much of it each one is"
  end

  def words_of(text) = Contact.fold(text).scan(/[\p{L}\d]{3,}/).to_set

  def own_pocket?(answer)
    case answer["payment_method"]
    when /\Aaltres|butxaca/i then true
    when /casal|targeta|transfer/i then false
    else answer.stop "payment_method"
    end
  end

  def owed_still?(answer)
    return false unless answer && own_pocket?(answer)

    # A guess would pay somebody twice, or never.
    answer.answer("reimbursed").then { it.nil? ? answer.stop("reimbursed") : !it }
  end

  def activity_of(row, date, near:)
    text = row["activity"].to_s.sub(LINE_BEFORE_NAME, "")
    purpose = PURPOSES.find { |_, words| text.match? words }&.first
    choice = purpose || activity_called(text, row, date, near)&.id
    wrong row, "activity" unless choice
    {activity_choice: choice}
  end

  # With a day instead of a name, the one of that day.
  def activity_called(text, row, date, near)
    if text.match?(/\A\d+[\/-]\d+[\/-]\d+\z/)
      activities.select { it.starts_at.to_date == row.date("activity") }.then { it.first if it.one? }
    elsif text.present?
      likeness = Activity::Likeness.new([text], date.in_time_zone, kind_name: "paid")
      activities.select { near.cover?(it.starts_at.to_date) && likeness.alike?(it) }.min_by { [(it.starts_at.to_date - date).abs, it.id] }
    end
  end

  def activities = @_activities ||= Activity.dated.includes(:current_editions).to_a

  def member_of(answer)
    name = Contact.fold(answer["name"])
    named = members.select { words_of(name).any? && words_of(name) <= words_of(it.name) }
    member = member_with(@folder.expense_members[name]) || (named.first if named.one?)
    member || (wrong(answer, "name") && nil)
  end

  def members = @_members ||= Member.includes(:identity).to_a

  # Who prepared the lists.
  def treasurer = @_treasurer ||= member_with(@folder.expense_members["*"]) || raise(Stopped, "expenses/members.tsv has to say with a * which member sent the lists")

  def member_with(address) = address && members.find { it.email_address == Identity.normalize_value_for(:email_address, address) }

  # Nil when the column is empty. A hyphen says that there is no file.
  def files_in(row)
    return unless row["receipt"]

    row["receipt"].split(/[,\s]+(?=https?:)|\s*,\s*/).map { (it[/[-\w]{25,}/] if it.match?(/\Ahttps?:/)) || it } - ["-"]
  end

  def entry(id, row, files, **fields) = Entry.new(id:, digest: digest_of(row), table: row.table, number: row.number, files:, fields:)

  def digest_of(row) = Digest::SHA256.hexdigest(row.cells.to_json)

  # Asked before its activity and member are looked for, because one that is here needs neither any more.
  def seen?(id, row)
    return false unless (known = @known[id])

    same = known.settings_digest == digest_of(row)
    # The number of the line is all that tells one from another there.
    raise Stopped, "#{row.table.name} has another expense in line #{row.number} than the last time" unless same || id.start_with?("form ")

    @counts[if known.deleted? then :expenses_deleted_here
    elsif same then :expenses_same
    else :expenses_changed_there
    end] += 1
    true
  end

  # To the disk, because together they are too much for the memory.
  def fetch(entry, place)
    wrong entry, "receipt" if entry.files.size > 2
    entry.files.first(2).filter_map do |file|
      path = @folder.receipt(file) || from_drive(file, place)
      next wrong(entry, "receipt") && nil unless path

      arrival = Expense::Arrival.new(upload_of(path))
      arrival.refusal ? wrong(entry, "receipt") && nil : arrival
    end
  end

  # A name for whoever downloads it, because that of Drive can say who sent it.
  def upload_of(path)
    ending = path.open("rb") { Marcel::Magic.by_magic it }&.extensions.to_a.first
    ActionDispatch::Http::UploadedFile.new(tempfile: path.open("rb"), filename: ["rebut", ending].compact.join("."))
  end

  def from_drive(id, place)
    return unless id.match?(/\A[-\w]{25,}\z/)

    @say["Reading the receipts"] unless @counts.key?(:files_from_drive)
    place.join(id).tap { it.binwrite GoogleDriveGateway.current(part: nil).read(id) }.tap { @counts[:files_from_drive] += 1 }
  rescue ApplicationGateway::Refused
    nil
  rescue ApplicationGateway::Unavailable
    raise Stopped, "Drive does not answer. Run it again later", cause: nil
  end

  def create(entry, files)
    fields = entry.fields.dup
    # Written here, because a new year is a row too.
    fields[:grant_year] = @_year_of_lists ||= GrantYear.covering(FIRST_DAY) if fields.delete(:of_lists)
    expense = Expense.new(**fields, several_receipts: files.many?, test_data: @test_data)
    files.zip(%i[receipt_arrival= payment_proof_arrival=]).each { |file, name| expense.public_send(name, file) }
    raise Stopped, "#{entry.table.name} has something in line #{entry.number} that does not fit: #{expense.errors.map(&:attribute).uniq.join(", ")}" unless expense.save

    ImportedRecord.create! source: SOURCE, outside_id: entry.id, record: expense, settings_digest: entry.digest, test_data: @test_data
    @counts[:"expenses_#{expense.state}"] += 1
    @counts[:expenses_owed_to_somebody] += 1 if entry.fields[:payment_method] == "own_pocket"
  end

  def wrong(place, column) = @wrong[[place.table.name, column]] |= [place.number]

  def stop_if_wrong
    return if @wrong.empty?

    raise Stopped, @wrong.map { |(name, column), lines| "#{name} has something in column #{column} that leads nowhere, in lines #{lines.sort.join(", ")}" }.join(". ")
  end
end
