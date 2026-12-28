# The sentences of the platform, for the person who approves them. They run in development and change files of
# config/wording, which are committed.
namespace :wording do
  desc "Leave an empty place in config/wording/english.yml for each sentence that is new or has changed"
  task english: :environment do
    wording = Wording.new.tap(&:prepare_english)
    puts "#{wording.without_english.size} sentences wait for their English.", wording.without_english.map { "- #{it.key}" }
  end

  desc "Write a page with every sentence in Catalan and English, and what is new marked: wording:page or wording:page[FILE]"
  task :page, [:file] => :environment do |_, arguments|
    file = Pathname(arguments[:file] || Rails.root.join("tmp/wording.html"))
    wording = Wording.new
    file.write wording.page
    puts "#{file}: #{wording.sentences.size} sentences, #{wording.waiting.size} to approve."
  end

  desc "Approve every sentence of the page, with the mark that it shows: wording:approve[MARK]"
  task :approve, [:mark] => :environment do |_, arguments|
    Wording.new.approve arguments[:mark]
    puts "Approved. Commit config/wording/approved.yml."
  rescue Wording::Missing, Wording::Changed => error
    abort error.message
  end
end
