class Wix::Importer
  include Wix::Counted

  # They are about the record, and stay when the words change. The others are made again with each text.
  NOTES_OF_RECORD = %w[address_taken cover_gone cover_not_a_picture settings_changed unknown_writer]

  def initialize(gateway:, folder: Wix::Folder.new, test_data: false, say: ->(_) {})
    @gateway, @folder, @test_data, @say = gateway, folder, test_data, say
    @counts = Hash.new(0)
  end

  def run
    texts = [*read(:posts, Wix::OldPost), *read(:events, Wix::OldEvent), *pages]
    twice = texts.map(&:id).tally.select { |_, times| times > 1 }.keys
    raise Stopped, "There is more than one #{twice.to_sentence}" if twice.any?

    archive = Wix::Archive.new(gateway: @gateway, test_data: @test_data, say: @say)
    @counts.merge! archive.bring(shown: not_in_folder(texts))
    leave_out archive.lost, texts
    EdgeTags.set(importing: true) { prepare texts }
    ApplicationRecord.transaction do
      EdgePurge.once_for_everything { bring texts }
      ActivityPair.look_for
      GoogleCalendar.ask
    end
    @counts
  rescue Wix::RichContent::Refused => refusal
    raise Stopped, refusal.message
  end

  private

  def read(name, kind) = whole(name).map { kind.new(it, old_addresses:) }

  def pages = @folder.pages(pictures_of: method(:pictures_of)).tap { @counts[:pages] = it.map(&:new_path).uniq.size }

  def pictures_of(gallery)
    list = @gateway.gallery(gallery)
    raise Stopped, "The gallery #{gallery} has #{list.total} pictures and gave #{list.items.size}" unless list.items.size == list.total

    list.items.map do |item|
      picture = item.dig("image", "imageInfo") or raise Stopped, "The gallery #{gallery} has something that is not a picture"
      (picture.is_a?(Hash) ? picture.fetch("id") : Wix::RichContent.id_in(picture)) or raise Stopped, "The gallery #{gallery} names a picture in a way that nobody has seen: #{picture}"
    end
  end

  # The list of the old site does not have every file that its texts show.
  def not_in_folder(texts) = texts.reject(&:left_out).map(&:kinds_shown).reduce({}, :merge).reject { |id, _| @folder.instead_of id }

  # One that the folder gave to an earlier import is still here.
  def leave_out(lost, texts)
    gone = lost.to_set - ImportedRecord.wix.where(outside_id: lost).pluck(:outside_id)
    @counts[:files_that_nobody_has] = gone.size
    texts.reject(&:left_out).each { it.leave_out gone }
  end

  def prepare(texts)
    @rows = ImportedRecord.wix.of_texts.includes(:record).index_by(&:outside_id)
    @first_time = @rows.empty?
    @media = Wix::Media.new(folder: @folder, test_data: @test_data, first_time: @first_time)
    # An album has the name in Catalan when there is one.
    @media.bring texts.reject { it.left_out || @rows[it.id]&.deleted? }.sort_by(&:language)
  end

  def bring(texts)
    texts.filter_map(&:left_out).tally.each { |reason, number| @counts[:"left_out_#{reason}"] = number }
    moving = texts.reject(&:left_out)
    of_pairs = moving.select { it.pair && it.new_path }.to_h { [it.pair, it.new_path] }
    moving.group_by { [it.model, it.new_path || of_pairs[it.pair] || it.pair || it.id] }.each_value { bring_record it }
    @counts[:gone_from_there] = (@rows.keys - texts.map(&:id)).size
    @counts[:addresses_waiting] = old_addresses.write.size
  end

  def bring_record(texts)
    mains = texts.group_by { language_of it }.sort.each_with_object([]) do |(_, same), chosen|
      chosen << same.max_by { [(it.pair && it.pair == chosen.first&.pair) ? 1 : 0, @rows.key?(it.id) ? 1 : 0, it.rank].flatten }
    end
    # A translation goes with its own post, also when a newer one has the address.
    pairs = (texts - mains).filter_map(&:pair)
    apart, together = texts.partition { it.pair.in? pairs }
    return [together, apart].each { bring_record it } if apart.any? && together.any?

    known = mains.filter_map { @rows[it.id] }.first
    record = known&.record
    address = texts.filter_map(&:new_path).first

    (mains | texts).each do |text|
      if @rows.key? text.id then follow text, @rows[text.id]
      elsif mains.exclude?(text) then bring_other(text, address)
      elsif known&.deleted? then @counts[:deleted_here] += 1
      else record = bring_new(text, record, address)
      end
    rescue ActiveRecord::RecordInvalid => error
      raise Stopped, "#{text.title}: #{error.message}"
    end
  end

  # Two posts had one address, and the older could not be opened. Two activities are one that was copied.
  def bring_other(text, address)
    (text.model == Activity) ? @counts[:left_out_copy] += 1 : bring_new(text, nil, address)
  end

  def bring_new(text, record, address)
    count_media text
    record ||= create(text)

    row = ImportedRecord.new(source: "wix", outside_id: text.id, record:, language: language_of(text), settings_digest: text.settings_digest, test_data: @test_data)
    record.newest_edition(row.language) ? keep_theirs(text, row) : write(text, row, :new)
    give_address(record, text, address)
    keep_old_address(record, text)
    publish row, text if @first_time
    row.update! notes: text.notes.uniq.presence
    record
  end

  def count_media(text) = text.counts.each { |what, number| @counts[what] += number }

  def create(text)
    text.model.create!(**text.settings(@media, author: writer_of(text)), test_data: @test_data)
  end

  def writer_of(text)
    return unless text.writer
    @folder.authors[text.writer].tap { |name| text.note({reason: :unknown_writer, detail: text.writer}) unless name }
  end

  def follow(text, row)
    return @counts[:deleted_here] += 1 if row.deleted?

    count_media text
    keep_old_address row.record, text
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
    agreed ? save(text, row, reading: row.edition.reading, theirs: nil) : save(text, row, theirs:, kept: row.notes.to_a)
  end

  def save(text, row, kept: row.notes.to_a.select { it["reason"].in? NOTES_OF_RECORD }, **)
    row.update!(text_digest: text.text_digest, notes: [*kept, *text.notes].uniq.presence, **)
  end

  def give_address(record, text, wanted)
    return if record.path || (wanted && record.move_to(wanted))

    record.give_address except: old_addresses.lines.values
    text.note({reason: :address_taken, detail: wanted}) if wanted
  end

  def keep_old_address(record, text)
    return if text.old_path.nil? || old_addresses.new_path(text.old_path)

    path = Address.decode(text.old_path)
    record.addresses.create! path:, kind: "wix" unless Address.exists?(path:)
  end

  def publish(row, text)
    draft = row.record.reload.draft_edition(row.language)
    draft.publish(by: nil) or raise Stopped, "#{text.title}: #{[draft, *draft.blocks].flat_map { it.errors.full_messages }.to_sentence}"
  end

  # What was found the first time stays, whatever words are added.
  def language_of(text) = @rows[text.id]&.language || text.language

  def old_addresses = @folder.old_addresses
end
