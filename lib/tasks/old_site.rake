namespace :old_site do
  desc "Bring the texts of the old site, also again. The folder holds what somebody has prepared: see Wix::Folder"
  task :import, [:folder] => :environment do |_, arguments|
    importer = Wix::Importer.new(gateway: WixGateway.current(part: nil), folder: Wix::Folder.new(arguments[:folder]), test_data: !Rails.configuration.x.live_services)
    importer.run.each { |name, count| puts "#{name.to_s.humanize}: #{count}" }
  rescue Wix::Importer::Stopped => stop
    abort "Nothing was written. #{stop.message}"
  end
end
