namespace :old_site do
  desc "Bring the files and texts of the old site, also again. The folder holds what somebody has prepared, or is - when it arrives as a tar: see Wix::Folder"
  task :import, [:folder] => :environment do |_, arguments|
    # Without a terminal, Ruby would keep the progress to itself until the end.
    $stdout.sync = true

    # A lost connection does not stop the import, so a second one could start. The lock is next to the
    # database, which two containers can share.
    File.open("#{ApplicationRecord.connection_db_config.database}.importing", "w") do |lock|
      abort "Another import is going on." unless lock.flock(File::LOCK_EX | File::LOCK_NB)

      import = lambda do |folder|
        importer = Wix::Importer.new(gateway: WixGateway.current(part: nil), folder:, test_data: !Rails.configuration.x.live_services, say: method(:puts))
        importer.run.each { |name, count| puts "#{name.to_s.humanize}: #{count}" }
      end
      (arguments[:folder] == "-") ? Wix::Folder.from($stdin, &import) : import.call(Wix::Folder.new(arguments[:folder]))
    end
  rescue Wix::Importer::Stopped => stop
    abort "No text was written. #{stop.message}"
  end
end
