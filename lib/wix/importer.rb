class Wix::Importer
  Stopped = Class.new(StandardError)

  def initialize(gateway:, folder: Wix::Folder.new, test_data: false)
    @gateway, @folder, @test_data = gateway, folder, test_data
    @counts = Hash.new(0)
  end

  def run
    texts = [*read(:posts, Wix::OldPost), *read(:events, Wix::OldEvent), *@folder.pages]
    ApplicationRecord.transaction { EdgePurge.once_for_everything { bring texts } }
    @counts
  rescue Wix::RichContent::Refused => refusal
    raise Stopped, refusal.message
  end

  private

  def read(name, kind)
    list = @gateway.public_send(name)
    there = list.items.pluck("id").uniq.size
    raise Stopped, "The old site has #{list.total} #{name} and gave #{there}" unless there == list.total

    @counts[name] = there
    list.items.map { kind.new(it, old_addresses:) }
  end

  def bring(texts)
    @rows = ImportedRecord.wix.of_texts.includes(:record).index_by(&:outside_id)
    @first_time = @rows.empty?
    @media = Wix::Media.new(links: @folder.links, test_data: @test_data)

    texts.filter_map(&:left_out).tally.each { |reason, number| @counts[:"left_out_#{reason}"] = number }
    moving = texts.reject(&:left_out)
    of_pairs = moving.select { it.pair && it.new_path }.to_h { [it.pair, it.new_path] }
    moving.group_by { [it.model, it.new_path || of_pairs[it.pair] || it.pair || it.id] }.each_value { bring_record it }
    @counts[:gone_from_there] = (@rows.keys - texts.map(&:id)).size
    @counts[:addresses_waiting] = old_addresses.write.size
  end

  def bring_record(texts)
    mains = texts.group_by { language_of it }.sort.map { |_, same| same.max_by { [@rows.key?(it.id) ? 1 : 0, it.rank].flatten } }
    others = texts - mains
    record = mains.filter_map { @rows[it.id] }.first&.then { it.deleted? ? (return count_all(:deleted_here, texts)) : it.record }
    mains.each { record = bring_text(it, record) }

    # Two posts had one address, and the older could not be opened. Two activities are one that was copied.
    others.each { (it.model == Activity) ? @counts[:left_out_copy] += 1 : bring_text(it, @rows[it.id]&.record) }
  end

  def count_all(name, texts) = @counts[name] += texts.size

  def bring_text(text, record)
    text.counts.each { |what, number| @counts[what] += number }
    row = @rows[text.id]
    return record.tap { follow text, row } if row
    record ||= create(text)

    row = ImportedRecord.new(source: "wix", outside_id: text.id, record:, language: language_of(text), settings_digest: text.settings_digest, test_data: @test_data)
    record.newest_edition(row.language) ? keep_theirs(text, row) : write(text, row, :new)
    give_addresses(record, text)
    publish row, text if @first_time
    row.update! notes: text.notes.uniq.presence
    record
  rescue ActiveRecord::RecordInvalid => error
    raise Stopped, "#{text.title}: #{error.message}"
  end

  def create(text)
    text.model.create!(**text.settings(@media, author: writer_of(text)), test_data: @test_data)
  end

  def writer_of(text)
    return unless text.writer
    @folder.authors[text.writer].tap { |name| text.note({reason: :unknown_writer, detail: text.writer}) unless name }
  end

  def follow(text, row)
    return @counts[:deleted_here] += 1 if row.deleted?

    text.note({reason: :settings_changed, detail: text.title}) if row.settings_digest != text.settings_digest
    row.settings_digest = text.settings_digest
    if row.text_digest == text.text_digest
      @counts[:same] += 1
      row.update! notes: [*row.notes, *text.notes].uniq.presence
    elsif row.untouched?
      write text, row, :changed
    else
      keep_theirs text, row
    end
  end

  def write(text, row, count)
    @counts[count] += 1
    draft = row.record.save_draft(row.language, seen: row.edition&.mark, by: nil, **text.content(@media))
    save text, row, reading: draft.reading, theirs: nil
  end

  def keep_theirs(text, row)
    theirs = text.content(@media)
    agreed = row.edition&.says?(**theirs)
    @counts[agreed ? :same : :changed_on_both_sides] += 1
    save text, row, **(agreed ? {reading: row.edition.reading, theirs: nil} : {theirs:})
  end

  def save(text, row, **)
    kept = row.notes.to_a.select { it["reason"] == "settings_changed" }
    row.update!(text_digest: text.text_digest, notes: [*kept, *text.notes].uniq.presence, **)
  end

  def give_addresses(record, text)
    wanted = text.new_path
    if record.path.nil? && !(wanted && record.move_to(wanted))
      record.give_address
      text.note({reason: :address_taken, detail: wanted}) if wanted
    end
    return if text.old_path.nil? || old_addresses.new_path(text.old_path) || Address.exists?(path: text.old_path)

    record.addresses.create! path: text.old_path, kind: "wix"
  end

  def publish(row, text)
    draft = row.record.reload.draft_edition(row.language)
    draft.publish(by: nil) or raise Stopped, "#{text.title}: #{[draft, *draft.blocks].flat_map { it.errors.full_messages }.to_sentence}"
  end

  # What was found the first time stays, whatever words are added.
  def language_of(text) = @rows[text.id]&.language || text.language

  def old_addresses = @folder.old_addresses
end
