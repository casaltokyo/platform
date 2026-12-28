# What was invented for trying the platform. It has a mark, and all of it goes before the site opens.
module TestData
  MARK = "test_data"

  class << self
    # Those that can hold something invented.
    def tables = ApplicationRecord.connection.then { |database| database.tables.select { database.column_exists? it, MARK } }.sort

    # How many rows of each table have the mark, without those that have none.
    def counts
      tables.to_h { |table| [table, ApplicationRecord.connection.select_value("SELECT COUNT(*) FROM #{table} WHERE #{MARK} = 1")] }.reject { |_, count| count.zero? }
    end
  end
end
