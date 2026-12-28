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

  desc "Bring the contacts, families, sales and messages of the old site, also again, after the texts. The folder is as for old_site:import"
  task :import_private, [:folder] => :environment do |_, arguments|
    bring.call(arguments[:folder], "Nothing was written.") { |**options| Wix::Private::Importer.new(**options) }
  end
end
