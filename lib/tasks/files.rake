namespace :files do
  desc "After the loss of the server's disk: bring back from R2 every file that is missing or damaged here"
  task restore: :environment do
    back, lost = StoredFile.bring_back
    puts "#{back} files came back from R2."
    next if lost.empty?

    abort ["#{lost.size} are not there either:", *lost.map { |file| [file.key, *file.attachments.map { "#{it.record_type} #{it.record_id}" }].join(" ") }].join("\n")
  end
end
