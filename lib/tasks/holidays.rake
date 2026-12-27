namespace :holidays do
  desc "Bring the list of public holidays that the Japanese government publishes, to commit it"
  task renew: :environment do
    published = Net::HTTP.get_response(URI(Holiday::SOURCE)).tap(&:value).body
    Holiday::FILE.write Holiday.tidy(published)
    puts "config/holidays.csv now ends on #{Holiday::FILE.readlines(chomp: true).last}."
  end
end
