Rake::Task["db:prepare"].enhance do
  FirstContent.create
  LegalText.write_missing
  LegacyAddresses.new.write
  # New holidays, or events that say something else, are no repair of the night.
  GoogleCalendar.ask
end

namespace :old_site do
  desc "Lead the addresses of the old site to their new pages, and name those whose page does not exist yet"
  task addresses: :environment do
    waiting = LegacyAddresses.new.write
    puts "#{waiting.size} addresses wait for their page:", waiting
  end
end
