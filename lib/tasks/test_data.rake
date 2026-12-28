namespace :test_data do
  listed = ->(counts) { counts.map { |table, count| "- #{table.humanize(capitalize: false)}: #{count}" } }

  desc "Show what test_data:delete would delete. Changes nothing"
  task look: :environment do
    counts, obstacles = TestData::Deletion.new.look
    next puts "There is nothing invented." if counts.empty?

    puts "This would go:", listed.call(counts)
    abort "\nIt cannot go yet, because something real needs it:\n#{obstacles.map { "- #{it}" }.join "\n"}" if obstacles.any?
  rescue TestData::Deletion::Refused => error
    abort error.message
  end

  desc "Delete everything that was invented for trying the platform, with its files"
  task delete: :environment do
    counts, folders, copies = TestData::Deletion.new.run
    next puts "There is nothing invented." if counts.empty?

    puts "Deleted:", listed.call(counts)
    puts "", "These folders of invented activities are still in Drive. Delete them there:", folders.map { "- #{it}" } if folders.any?
    puts "", "These folders in Drive still have photos that somebody sent in a trial. Delete them there:", copies.map { |name, count| "- #{name}: #{count}" } if copies.any?
    puts "", "If something of the old site was imported before this, repeat both imports now: what somebody had tried with a real address held the real data back."
  rescue TestData::Deletion::Refused => error
    abort "Nothing was deleted. #{error.message}"
  end
end
