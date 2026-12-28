namespace :rehearsal do
  desc "Write a little invented data into an empty platform, to try a move with it"
  task fill: :environment do
    Rehearsal.fill
    puts "Filled."
  rescue Rehearsal::RealPeople => error
    abort error.message
  end

  desc "Say how much there is of everything, to compare a server with the one that it moves to"
  task count: :environment do
    puts Rehearsal.count, Rehearsal.files
  end
end
