# Brings the packs of lessons that somebody paid before this platform and has not used up, from a list that each teacher
# confirms. Nobody gets a mail, and there is nothing to pay: the money is with what was sold in the old site.
class Sheets::Lessons
  Stopped = Wix::Counted::Stopped

  SOURCE = "lessons"

  def initialize(folder:, test_data: false, **)
    @folder, @test_data = folder, test_data
    @counts = Hash.new(0)
    # What a person has to correct, by column, so that they see it all at once.
    @wrong = Hash.new { |all, column| all[column] = [] }
  end

  def run
    @known = ImportedRecord.where(source: SOURCE).includes(:record).index_by(&:outside_id)
    stop_when_twice @folder.lessons
    @missing = @known.except(*@folder.lessons.map { id_of it }).values.reject(&:deleted?).map(&:record).select { it.paid? && it.left.positive? }
    packs = @folder.lessons.to_h { [it, (pack_of(it) if to_write?(it))] }
    raise Stopped, "lessons.tsv has something that cannot be used: #{@wrong.map { |column, lines| "#{column} in line #{lines.join(", ")}" }.join("; ")}" if @wrong.any?

    compare packs.keys
    ApplicationRecord.transaction do
      packs.each_key { |row| %w[email teacher].each { contact(row, it)&.kept_unless @test_data } }
      packs.each { |row, pack| bring row, pack }
    end
    @counts
  end

  private

  # What is here as the list has it, or was used up before it came, needs neither its price nor a day that is to come.
  def to_write?(row)
    known = @known[id_of(row)] or return !number(row, "left")&.zero?
    !known.deleted? && known.settings_digest != digest_of(row) && !changed_here?(known)
  end

  # What was marked or changed here is newer than the list. Joining two contacts saves the pack too, and is no change of it.
  def changed_here?(known) = known.record.stopped? || known.record.lessons.any? || known.record.last_save&.saved_at&.after?(known.updated_at)

  def pack_of(row)
    offer = offer_of(row)
    lesson_count = number(row, "lessons") || offer&.lesson_count
    left = number(row, "left")
    # Bought then, for the rule about long contracts and for the days on which a lesson can have been given.
    bought_on = row.date("bought_on")
    pack = LessonPack.new(state: "paid", contact: contact(row, "email"), teacher: contact(row, "teacher"), name_ca: offer&.name_ca, name_ja: offer&.name_ja, price: row.yen("price") || offer&.price,
      lesson_count:, given_before: (lesson_count - left if lesson_count && left), expires_on: row.date("expires_on"), paid_at: bought_on, created_at: bought_on, test_data: @test_data)
    pack.language = pack.contact&.language || "ca"
    {"pack" => offer, "left" => left, "bought_on" => bought_on&.then { it <= Date.current }}.each { |column, right| wrong row, column unless right }
    pack.validate
    known = @known[id_of(row)]
    # One that is here can have ended since. Any other day that is over is a mistake.
    pack.errors.delete :expires_on if known && pack.expires_on == known.record.expires_on
    # Its day or address was corrected, and this would be the same pack again.
    %w[bought_on email].each { wrong row, it } if known.nil? && pack.contact && @missing.any? { it.contact == pack.contact }
    {"email" => :contact_id, "expires_on" => :expires_on, "left" => :given_before, "lessons" => :lesson_count, "price" => :price, "teacher" => :teacher_id}
      .each { |column, name| wrong row, column if offer && pack.errors.include?(name) }
    pack
  end

  # Two on sale can have one name, and then the lessons or the price say which.
  def offer_of(row)
    offers = PackOffer.where(name_ca: row["pack"]&.squish)
    {lesson_count: number(row, "lessons"), price: row.yen("price")}.compact.each { |name, value| offers = offers.where(name => value) if offers.many? }
    offers.first if offers.one?
  end

  # Only somebody who is here already: whoever deleted their data does not come back with this list.
  def contact(row, column) = row[column] && Identity.find_by(email_address: row[column])&.contact

  def number(row, column) = row[column]&.then { it.match?(/\A\d+\z/) ? it.to_i : row.stop(column) }

  def wrong(row, column) = @wrong[column] |= [row.number]

  def stop_when_twice(rows)
    twice = rows.group_by { id_of it }.values.select(&:many?)
    raise Stopped, "lessons.tsv has the same pack twice, in line #{twice.flatten.map(&:number).join(", ")}. Two that are equal need another day in bought_on" if twice.any?
  end

  # What each teacher says that they still have to give.
  def compare(rows)
    said = @folder.lesson_totals.group_by { contact it, "teacher" }
    raise Stopped, "lessons_totals.tsv needs one line for each teacher of lessons.tsv, and no other" unless said.values.all?(&:one?) && said.keys.to_set == rows.map { contact it, "teacher" }.to_set

    said.each do |teacher, (row)|
      theirs = rows.select { contact(it, "teacher") == teacher }
      {"packs" => theirs.size, "left" => theirs.sum { number(it, "left") || it.stop("left") }}.each do |column, ours|
        raise Stopped, "lessons.tsv has #{ours} #{column} for the teacher in line #{row.number} of lessons_totals.tsv, which says #{number(row, column) || "nothing"}" unless number(row, column) == ours
      end
    end
  end

  def bring(row, pack)
    known = @known[id_of(row)]
    if known.nil? then pack ? bring_new(row, pack) : @counts[:packs_used_up] += 1
    elsif known.deleted? then @counts[:packs_deleted_here] += 1
    elsif known.settings_digest == digest_of(row) then @counts[:packs_same] += 1
    elsif pack.nil? then @counts[:packs_changed_here] += 1
    else
      known.record.update_columns pack.slice(:expires_on, :given_before, :lesson_count, :name_ca, :name_ja, :price, :teacher_id)
      known.update! settings_digest: digest_of(row)
      @counts[:packs_changed_there] += 1
    end
  end

  def bring_new(row, pack)
    pack.save!
    ImportedRecord.create! source: SOURCE, outside_id: id_of(row), record: pack, settings_digest: digest_of(row), test_data: @test_data
    @counts[:packs_new] += 1
    @counts[:lessons_left] += pack.left
  end

  # Not the address itself, which would stay here after the person is deleted.
  def id_of(row) = Digest::SHA256.hexdigest([Identity.normalize_value_for(:email_address, row["email"].to_s), row.date("bought_on")].join(" "))
  def digest_of(row) = Digest::SHA256.hexdigest(row.cells.values_at("pack", "lessons", "price", "left", "expires_on", "teacher").to_json)
end
