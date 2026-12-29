# To try a move of the platform to another server, and to compare both sides of a real one.
class Rehearsal
  # These grow or shrink while nobody does anything, or are the work of one server.
  BY_ITSELF = %w[activity_folders board_notices edge_purges edge_requests google_calendars holiday_lists incidents sessions stored_files]

  RealPeople = Class.new(StandardError)

  class << self
    # A little of everything that a move can lose: a row, a text, something encrypted and a file.
    def fill
      raise RealPeople, "There are people here who are not invented. This is only for an empty platform." if [Contact, Member].any? { it.where(test_data: false).exists? }

      ApplicationRecord.transaction do
        Member.create! name: "Anna Prova", email_address: "rehearsal-member@example.com", test_data: true
        family = Family.create!(test_data: true)
        Contact.for "rehearsal-family@example.com", name: "Berta Prova", family:, test_data: true
        family.children.create! name: "Pau Inventat", birth_date: Date.new(2021, 2, 28), allergies: "Cacauets", test_data: true
        activity = Activity.create!(kind_name: "free", starts_at: 30.days.from_now, ends_at: 30.days.from_now + 2.hours, test_data: true)
        activity.save_draft "ca", seen: nil, by: nil, title: "Passejada de prova", blocks: [{kind: "text", body: "<p>Un text inventat.</p>"}]
      end
      ActiveStorage::Blob.create_and_upload! io: StringIO.new(Random.bytes(100_000)), filename: "prova.bin", content_type: "application/octet-stream", identify: false
    end

    # A line for each table, and then what only the key of the credentials can read. No name leaves it.
    def count
      database = ApplicationRecord.connection
      tables = database.tables.grep_v(TestData::Deletion::NOT_OURS).sort - BY_ITSELF
      [*tables.map { |table| "table #{table}: #{database.select_value "SELECT COUNT(*) FROM #{database.quote_table_name table}"}" }, "children whose name can be read: #{readable_children}"]
    end

    def files
      ["files that are whole on this disk: #{ActiveStorage::Blob.find_each.count { StoredFile.on_disk? it }} of #{ActiveStorage::Blob.count}",
        "files without their second copy: #{ActiveStorage::Blob.where.not(key: StoredFile.done.select(:key)).count}"]
    end

    private

    # Without the reader, which writes down who looked.
    def readable_children = Child.find_each.count { it[:name].present? }
  end
end
