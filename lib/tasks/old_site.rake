namespace :old_site do
  # Gives the importer that the block makes the folder, and prints how many it brought.
  bring = lambda do |folder, nothing_written, &importer|
    # Without a terminal, Ruby would keep the progress to itself until the end.
    $stdout.sync = true

    # A lost connection does not stop the import, so a second one could start. The lock is next to the
    # database, which two containers can share.
    File.open("#{ApplicationRecord.connection_db_config.database}.importing", "w") do |lock|
      abort "Another import is going on." unless lock.flock(File::LOCK_EX | File::LOCK_NB)

      import = lambda do |prepared|
        importer.call(gateway: WixGateway.current(part: nil), folder: prepared, test_data: !Rails.configuration.x.live_services, say: method(:puts))
          .run.each { |name, count| puts "#{name.to_s.humanize}: #{count}" }
      end
      (folder == "-") ? Wix::Folder.from($stdin, &import) : import.call(Wix::Folder.new(folder))
    end
  rescue Wix::Counted::Stopped => stop
    abort "#{nothing_written} #{stop.message}"
  end

  desc "Bring the files and texts of the old site, also again. The folder holds what somebody has prepared, or is - when it arrives as a tar: see Wix::Folder"
  task :import, [:folder] => :environment do |_, arguments|
    bring.call(arguments[:folder], "No text was written.") { |**options| Wix::Importer.new(**options) }
  end

  desc "Bring the activities of the calendar sheets and of the Patufets, also again, after the texts. The folder is as for old_site:import"
  task :import_activities, [:folder] => :environment do |_, arguments|
    bring.call(arguments[:folder], "No activity was written.") { |**options| Sheets::Activities.new(**options) }
  end

  desc "Bring the expenses since October 2025, also again, after the activities. The folder is as for old_site:import"
  task :import_expenses, [:folder] => :environment do |_, arguments|
    bring.call(arguments[:folder], "No expense was written.") { |**options| Sheets::Expenses.new(**options) }
  end

  desc "Bring the packs of lessons that are not used up, also again, after the contacts. The folder is as for old_site:import"
  task :import_lessons, [:folder] => :environment do |_, arguments|
    bring.call(arguments[:folder], "No pack was written.") { |**options| Sheets::Lessons.new(**options) }
  end

  desc "Ask the assistant to read the receipts that came with old_site:import_expenses and wait for the treasurer"
  task read_receipts: :environment do
    puts "Receipts to read: #{Sheets::Expenses.ask_for_readings}"
  end

  desc "Bring the contacts, families, sales and messages of the old site, also again, after the texts. The folder is as for old_site:import"
  task :import_private, [:folder] => :environment do |_, arguments|
    bring.call(arguments[:folder], "Nothing was written.") { |**options| Wix::Private::Importer.new(**options) }
  end
end
