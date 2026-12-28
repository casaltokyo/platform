namespace :corrections do
  desc "Write the texts of the old site that nobody has read as they are now, in an empty folder outside the repository"
  task :texts, [:folder] => :environment do |_, arguments|
    batches = Correction::Batches.new(arguments.fetch(:folder))
    batches.write
    batches.counts.each { |name, count| puts "#{name.to_s.humanize}: #{count}" }
  end

  desc "Load what was found in them. The form of the file is in Correction::FileLoader"
  task :load, [:path] => :environment do |_, arguments|
    # In development every query is in the log, with the words.
    loader = ActiveRecord::Base.logger.silence { Correction::FileLoader.new(arguments.fetch(:path)).load }
    loader.counts.each { |name, count| puts "#{name.to_s.humanize}: #{count}" }
    abort ["These were not loaded, nor anything else about their texts:", *loader.problems].join("\n") if loader.problems.any?
  end
end
