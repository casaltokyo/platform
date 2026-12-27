namespace :old_site do
  desc "Bring the files and texts of the old site, also again. The folder holds what somebody has prepared, or is - when it arrives as a tar: see Wix::Folder"
  task :import, [:folder] => :environment do |_, arguments|
    # A connection that is lost leaves the import going. Next to the database, which two containers can share.
    lock = File.open("#{ApplicationRecord.connection_db_config.database}.importing", "w")
    abort "Another import is going on." unless lock.flock(File::LOCK_EX | File::LOCK_NB)

    import = lambda do |folder|
      importer = Wix::Importer.new(gateway: WixGateway.current(part: nil), folder:, test_data: !Rails.configuration.x.live_services, say: method(:puts))
      importer.run.each { |name, count| puts "#{name.to_s.humanize}: #{count}" }
    end
    (arguments[:folder] == "-") ? Wix::Folder.from($stdin, &import) : import.call(Wix::Folder.new(arguments[:folder]))
  rescue Wix::Importer::Stopped => stop
    abort "No text was written. #{stop.message}"
  ensure
    lock&.close
  end
end
