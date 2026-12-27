namespace :assistant do
  desc "Ask the real models for a translation and to read a receipt, with invented material (needs the key, costs a few cents)"
  task try: :environment do
    # Also away from the server: the stand-in would prove nothing.
    before = Rails.configuration.x.live_services
    Rails.configuration.x.live_services = true
    missing = ServiceKeys.missing(OpenRouterGateway.keys)
    abort "Nothing was asked. Missing keys: #{missing.join ", "}" if missing.any?
    abort "Not everything worked." unless AssistantTrial.run
  ensure
    Rails.configuration.x.live_services = before
  end

  desc "Add the words of config/glossary.yml that the glossary does not have"
  task load_glossary: :environment do
    puts "Added #{GlossaryEntry.load_file} words."
  end
end
