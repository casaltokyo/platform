namespace :manuals do
  desc "Add to a manual what a YAML file has and the manual has not: manuals:load[path]. The form of the file is in Manual::FileLoader"
  task :load, [:path] => :environment do |_, arguments|
    loader = Manual::FileLoader.new(arguments.fetch(:path))
    added = loader.load
    puts "#{loader.manual.name}: added #{added.map { |list, count| "#{count} #{list}" }.join(", ")}."
  end
end
