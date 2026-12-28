namespace :launch do
  # Until the domain moves, the address of visitors is still the old site. So without a name it is the first one, where
  # the platform always is.
  said = lambda do |host|
    others = Rails.configuration.x.site_hosts - [host]
    puts "This is about https://#{host}.", *("Once the domain has moved, look at the other addresses too: #{others.map { Launch.command "launch:check[#{it}]" }.join ", "}." if others.any?), ""
  end

  # With LIST=file, also the addresses of that file, one in each line.
  others = -> { ENV["LIST"] ? File.readlines(ENV["LIST"], chomp: true) : [] }
  host_of = ->(arguments) { arguments[:host] || Rails.configuration.x.site_hosts.first || abort("No address to look at: APP_HOSTS is empty.") }

  not_checked = ->(error) { "Not checked. #{error.message}. Run this again in some minutes. If it says the same, tell whoever maintains the platform." }

  question_named = ->(name) { Launch::Confirmations.find(name) || abort("There is no \"#{name}\". There are: #{Launch::Confirmations::ALL.map(&:name).join ", "}.") }

  desc "Look whether the live site is ready, and list what waits for a person: launch:check or launch:check[www.example.com]"
  task :check, [:host] => :environment do |_, arguments|
    host = host_of.call(arguments).tap(&said)
    check = Launch::Check.new(host, other_addresses: others.call)
    puts check.summary
    problems = check.problems
    waiting = Launch::Waiting.new.list
    puts "", "What waits for a person (#{waiting.size}):", waiting.map { "- #{it}" } if waiting.any?
    abort "\nNot ready. What is wrong (#{problems.size}):\n#{problems.map { "- #{it}" }.join "\n"}" if problems.any?
    puts "", "What the platform does by itself is ready."
  rescue Launch::Unreachable => error
    abort not_checked.call(error)
  end

  desc "Say whether the site can open: the same as launch:check, and nothing may wait for a person"
  task :open, [:host] => :environment do |_, arguments|
    host = host_of.call(arguments).tap(&said)
    problems = [*Launch::Check.new(host, other_addresses: others.call).problems, *Launch::Waiting.new.list]
    abort "The site cannot open yet (#{problems.size}):\n#{problems.map { "- #{it}" }.join "\n"}" if problems.any?
    puts "The site can open. Nothing is wrong and nothing waits for a person."
  rescue Launch::Unreachable => error
    abort not_checked.call(error)
  end

  desc "Save pictures of the same pages of a site, to compare it with another one: launch:captures[www.example.com,FOLDER,/blog/a-post]"
  task :captures, %i[host folder post] => :environment do |_, arguments|
    abort "It needs the site, a folder outside the repository and the address of a post, as docs/moving_day.md says." unless arguments.to_h.size == 3
    puts Launch::Captures.new(arguments[:host], folder: arguments[:folder], post: arguments[:post]).take
  rescue Launch::Captures::InTheRepository => error
    abort error.message
  end

  desc "Say that you have seen something that no program can see: launch:confirm[phones], or launch:confirm for the list"
  task :confirm, [:name] => :environment do |_, arguments|
    next puts Launch::Confirmations::ALL.map { "#{LaunchStep.done?(it.name) ? "[x]" : "[ ]"} #{it.name}: #{it.words}" } unless arguments[:name]

    question = question_named.call(arguments[:name])
    LaunchStep.finish question.name
    puts "Confirmed: #{question.words}"
  end

  desc "Take back what launch:confirm said"
  task :take_back, [:name] => :environment do |_, arguments|
    question = question_named.call(arguments[:name])
    LaunchStep.undo question.name
    puts "Not confirmed any more: #{question.words}"
  end
end
