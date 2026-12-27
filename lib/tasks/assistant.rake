namespace :assistant do
  desc "Ask the real models (needs the key, costs a few cents): to translate and read invented material, or with assistant:try[/qui-som] to translate that page"
  task :try, [:path] => :environment do |_, arguments|
    # Also away from the server: the stand-in would prove nothing.
    before = Rails.configuration.x.live_services
    Rails.configuration.x.live_services = true
    missing = ServiceKeys.missing(OpenRouterGateway.keys)
    abort "Nothing was asked. Missing keys: #{missing.join ", "}" if missing.any?
    abort "Not everything worked." unless arguments[:path] ? AssistantTrial.translate(arguments[:path]) : AssistantTrial.run
  ensure
    Rails.configuration.x.live_services = before
  end

  desc "Add the words of config/glossary.yml that the glossary does not have"
  task load_glossary: :environment do
    puts "Added #{GlossaryEntry.load_file} words."
  end
end
