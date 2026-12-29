# Deletes every row with the mark, what belongs to it and its files, all or nothing. No callback of a model runs, because
# those tell people, services and the board. It stops when something without the mark needs what would go.
class TestData::Deletion
  Refused = Class.new(StandardError)

  # The tables without the mark whose rows are a piece of another record, with what they belong to.
  PIECES = {
    "access_codes" => %w[identity_id],
    "access_records" => %w[child_id attendee_id],
    "action_text_rich_texts" => %w[record_id],
    "active_storage_attachments" => %w[record_id],
    "active_storage_variant_records" => %w[blob_id],
    "activity_pairs" => %w[activity_id old_id],
    "addresses" => %w[owner_id],
    "blocks" => %w[edition_id],
    "board_notices" => %w[subject_id],
    "booking_holds" => %w[booking_id],
    "booking_messages" => %w[booking_id],
    "changes_exports" => %w[member_id],
    "consents" => %w[contact_id photo_sender_id],
    "corrections" => %w[owner_id],
    "course_decisions" => %w[activity_id],
    "discord_accounts" => %w[member_id],
    "discord_link_codes" => %w[member_id],
    "discord_receipts" => %w[member_id],
    "donation_messages" => %w[donation_id],
    "duty_turns" => %w[member_id],
    "editions" => %w[owner_id],
    "guest_exports" => %w[activity_id member_id],
    "guest_notice_batches" => %w[guest_notice_id],
    "guest_notice_deliveries" => %w[guest_notice_id contact_id booking_id],
    "incidents" => %w[record_id],
    "last_saves" => %w[record_id],
    "lesson_pack_messages" => %w[lesson_pack_id],
    "lessons" => %w[lesson_pack_id],
    "message_dispatches" => %w[message_id],
    "messages" => %w[conversation_id],
    "newsletter_issue_batches" => %w[newsletter_issue_id],
    "newsletter_issue_deliveries" => %w[newsletter_issue_id contact_id],
    "passkeys" => %w[identity_id],
    "personal_link_openings" => %w[personal_link_id],
    "photo_checks" => %w[photo_id activity_id video],
    "photo_web_versions" => %w[photo_id],
    "rates" => %w[activity_id],
    "sessions" => %w[identity_id],
    "suppression_updates" => %w[identity_id],
    "text_readings" => %w[owner_id]
  }

  # Those that hold nothing of what somebody invented. A file goes with its last attachment.
  KEPT = %w[active_storage_blobs assistant_calls calendar_repairs contact_cleanups edge_purges edge_requests google_calendars grant_years
    holiday_lists launch_steps menu_entries parts passkey_challenges registered_addresses stored_files webhook_events]

  # Those of Rails, of SQLite, and of Litestream, which makes its own where it copies the database.
  NOT_OURS = /\A(_litestream_|solid_|sqlite_|schema_migrations\z|ar_internal_metadata\z)/

  # The database does not know that these columns point at another table.
  UNDECLARED = {"blocks" => {"parent_id" => "blocks"}, "identities" => {"contact_id" => "contacts"}, "photo_checks" => {"video" => "site_files"}, "tasks" => {"manual_task_id" => "manual_tasks"}}
  # What is real goes on without these.
  LEFT_EMPTY = {"contacts" => %w[family_id], "lessons" => %w[personal_link_id]}
  # Texts that can hold the identifier of another record.
  MENTIONS = {"blocks" => "settings", "grant_samples" => "photo_ids", "imported_records" => "theirs", "incidents" => "job"}
  IDENTIFIER = /\h{8}(?:-\h{4}){3}-\h{12}/

  Link = Data.define(:column, :to, :type, :cleared)

  class << self
    # A table that nobody has said anything about.
    def unknown_tables = connection.tables.grep_v(NOT_OURS) - TestData.tables - PIECES.keys - KEPT

    def connection = ApplicationRecord.connection
  end

  delegate :connection, to: :class

  # What would go, and what stands in the way. Changes nothing.
  def look
    find_all
    [counts, obstacles]
  end

  # Gives how many rows went from each table, and what is left in Drive: folders of invented activities, and those of real
  # ones with a photo that somebody sent in a trial.
  def run
    # The purges are written down with the deletion, because a file that is gone cannot say its tag again.
    ApplicationRecord.transaction do
      tags = []
      EdgePurge.once_for_everything do
        find_all
        raise Refused, "Something real needs what was invented:\n#{obstacles.map { "- #{it}" }.join "\n"}" if obstacles.any?

        folders = Activity::Folder.where(id: @gone["activity_folders"].to_a).where.not(drive_id: nil).pluck(:name)
        copies = PhotoUpload.where(id: @gone["photo_uploads"].to_a).where.not(drive_id: nil).where.not(folder_id: @gone["activity_folders"].to_a).joins(:folder).group("activity_folders.name").count
        lost_guests = (Booking.where(id: @gone["bookings"].to_a).distinct.pluck(:activity_id) - @gone["activities"].to_a)
        tags = ActiveStorage::Blob.where(id: @gone["active_storage_blobs"].to_a, service_name: StoredFile::PUBLIC).pluck(:key).map { StoredFile.edge_tag_of it }
        delete_rows
        Activity.where(id: lost_guests).find_each(&:follow_bookings)
        MenuEntry.find_each(&:save!)
        GoogleCalendar.ask
        [counts, folders.sort, copies.sort]
      end.tap { EdgePurge.ask tags }
    end
  end

  private

  def counts = @gone.transform_values(&:size).reject { |_, count| count.zero? }.sort.to_h

  def find_all
    raise Refused, "Nobody has said whether these tables can hold something invented: #{self.class.unknown_tables.join ", "}." if self.class.unknown_tables.any?

    @tables = connection.tables.grep_v(NOT_OURS)
    @marked = TestData.tables
    @links = @tables.to_h { [it, links_of(it)] }
    @rows = @tables.to_h { [it, rows_of(it)] }
    @gone = @tables.to_h { [it, Set.new] }
    @identifiers = Set.new
    @marked.each { |table| mark_as_going table, model_of(table).where(TestData::MARK => true).ids }
    @obstacles = nil
    nil while pieces_of_what_goes + files_without_owner > 0
    reimbursements_left_empty
  end

  # Says how many it found, because a piece can have pieces.
  def pieces_of_what_goes
    PIECES.sum do |table, owners|
      links = @links[table].select { owners.include? it.column }
      take(table) { |row| links.any? { goes?(row, it) } || (table == "incidents" && mentions_what_goes?(table, row)) }
    end
  end

  def files_without_owner
    attached = @rows["active_storage_attachments"].group_by { it["blob_id"] }
    take("active_storage_blobs") { |blob| attached[blob["id"]]&.all? { @gone["active_storage_attachments"].include? it["id"] } }
  end

  # What was owed only for something invented is owed no more. One that was paid keeps its amount.
  def reimbursements_left_empty
    pending = Reimbursement.pending.ids.to_set
    owed = Reimbursement::OWED.flat_map { |name| @rows[name.to_s].map { |row| [row["reimbursement_id"], @gone[name.to_s].include?(row["id"])] } }.group_by(&:first)
    take("reimbursements") { |row| pending.include?(row["id"]) && owed[row["id"]]&.all?(&:last) }
  end

  def take(table)
    found = @rows[table].reject { @gone[table].include? it["id"] }.select { yield it }
    mark_as_going table, found.pluck("id")
    found.size
  end

  def mark_as_going(table, ids)
    @gone[table].merge ids
    @identifiers.merge ids
  end

  def goes?(row, link)
    id = row[link.column] or return false
    to = link.to || row[link.type].constantize.table_name
    @gone.fetch(to).include? id
  end

  def mentions_what_goes?(table, row) = row[MENTIONS[table]].to_s.scan(IDENTIFIER).any? { @identifiers.include? it }

  def obstacles
    @obstacles ||= @tables.flat_map do |table|
      staying = @rows[table].reject { @gone[table].include? it["id"] }
      by_link = @links[table].reject(&:cleared).to_h { |link| [link.column, staying.select { goes?(it, link) }] }
      by_link[MENTIONS[table]] = shown(table, staying.select { mentions_what_goes?(table, it) }) if MENTIONS[table]
      by_link.reject { |_, rows| rows.empty? }.map do |column, rows|
        "#{rows.size} in \"#{table}\" without the mark need something invented (#{column}): #{rows.map { name_of table, it }.uniq.first(5).join ", "}"
      end
    end
  end

  # An archived text never changes, so nobody could take the picture out, and visitors do not see it.
  def shown(table, rows)
    return rows unless table == "blocks"

    ids = Block.where(id: rows.pluck("id")).joins(:edition).merge(Edition.where.not(state: "archived")).ids.to_set
    rows.select { ids.include? it["id"] }
  end

  def name_of(table, row)
    owner =
      case table
      when "blocks" then Block.find(row["id"]).edition.owner
      when "imported_records" then ImportedRecord.find(row["id"]).record
      end
    owner ? "#{owner.model_name.human} #{owner.try(:path) || owner.id}" : row["id"]
  end

  def links_of(table)
    columns = connection.columns(table).map(&:name)
    declared = connection.foreign_keys(table).map { Link.new(column: it.column, to: it.to_table, type: nil, cleared: (it.on_delete == :nullify && @marked.exclude?(table)) || it.column.in?(LEFT_EMPTY.fetch(table, []))) }
    polymorphic = columns.filter_map { |type| Link.new(column: type.sub(/_type\z/, "_id"), to: nil, type:, cleared: false) if type.end_with?("_type") && columns.include?(type.sub(/_type\z/, "_id")) }
    declared + polymorphic + UNDECLARED.fetch(table, {}).map { |column, to| Link.new(column:, to:, type: nil, cleared: false) }
  end

  # The table alone, without what its real model does.
  def model_of(table) = (@_models ||= {})[table] ||= Class.new(ApplicationRecord) { self.table_name = table }

  def rows_of(table) = columns_of(table).then { |columns| model_of(table).pluck(*columns).map { |values| columns.zip(Array(values)).to_h } }

  def columns_of(table) = ["id", *@links[table].flat_map { [it.column, it.type] }, MENTIONS[table]].compact.uniq

  def empty(table, link)
    @gone[link.to].each_slice(500) { |ids| model_of(table).where(link.column => ids).update_all(link.column => nil) }
  end

  # The order does not matter: the database looks at what points where when the transaction ends.
  def delete_rows
    connection.execute "PRAGMA defer_foreign_keys = ON"
    LEFT_EMPTY.each { |table, columns| @links[table].select { columns.include? it.column }.each { |link| empty table, link } }
    files = @gone["active_storage_blobs"]
    @gone.except("active_storage_blobs").each do |table, ids|
      ids.each_slice(500) { |some| model_of(table).where(id: some).delete_all }
    end
    # With their callbacks, which take the file from the disk, Cloudflare and R2.
    ActiveStorage::Blob.where(id: files.to_a).find_each(&:destroy!)
  end
end
