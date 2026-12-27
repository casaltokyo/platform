# Writes the texts of the old site that nobody has read as they are now, for whoever looks for their mistakes. Each
# file has a few records, with both languages of each and what the record says: its dates, place and prices.
# docs/reading_the_old_texts.md says how to read them, and Correction::FileLoader what to write.
class Correction::Batches
  RECORDS = 10

  attr_reader :counts

  # The files are texts of the Casal, which no repository holds.
  def initialize(folder)
    @folder = Pathname(folder).expand_path
    raise ArgumentError, "The folder has to be outside any repository" if @folder.ascend.any? { it.join(".git").exist? }

    @folder.mkpath
    raise ArgumentError, "The folder has to be empty" unless @folder.empty?
  end

  def write
    owners = TextReading.owners
    unread = TextReading.unread(owners)
    batches = owners.select { it.in? unread.map(&:owner) }.each_slice(RECORDS).to_a
    batches.each.with_index(1) { |some, number| save format("texts-%03d.yml", number), some.map { record(it, unread) } }
    save "glossary.yml", GlossaryEntry.in_order.map { it.slice(:catalan, :japanese, :note).compact }
    @counts = {files: batches.size, texts: unread.size, being_written: owners.flat_map(&:newest_editions).count(&:being_written?)}
  end

  private

  def save(name, content) = @folder.join(name).open("wx", 0o600) { it.write content.as_json.to_yaml(line_width: -1) }

  def record(owner, unread)
    {record: "#{owner.class.polymorphic_name}/#{owner.id}", address: owner.path, facts: facts(owner),
     texts: owner.newest_editions.to_h { [it.language, {reading: it.reading, unread: it.in?(unread), words: it.texts}] }}
  end

  def facts(owner)
    case owner
    when Activity then of_activity(owner)
    when Post then {published: time(owner.published_at), author: owner.author}.compact
    else {}
    end
  end

  def of_activity(activity)
    {starts: time(activity.starts_at), ends: time(activity.ends_at), cancelled: activity.cancelled_at.present?, kind: activity.kind_name,
     sign_up_opens: time(activity.sign_up_opens_at), sign_up_closes: time(activity.sign_up_closes_at),
     venue: activity.venue&.slice(:name_ca, :name_ja, :address, :station_ca, :station_ja, :meeting_point_ca, :meeting_point_ja)&.compact,
     prices: activity.rates.map { it.slice(:category, :name_ca, :name_ja, :price).compact }.presence}.compact
  end

  # With the day of the week, which a text often says too.
  def time(moment) = moment&.strftime("%F %H:%M, %A")
end
