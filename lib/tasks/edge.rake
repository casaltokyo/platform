namespace :edge do
  desc "Send the settings and cache rules of config/edge.yml to Cloudflare"
  task apply: :environment do
    missing = ServiceKeys.missing(CloudflareGateway.keys)
    # Without them the public site cannot be on, so there is nothing to store.
    next puts "Nothing sent to Cloudflare. Missing keys: #{missing.join ", "}" if missing.any?

    changes = Rails.application.config_for(:edge).fetch(:changes)
    changes.each { |change| CloudflareGateway.current(part: nil).change(change[:path], change[:body], **change.slice(:method)) }
    puts "Sent #{changes.size} settings to Cloudflare."
  end

  desc "Purge every public page"
  task purge: :environment do
    EdgePurge.ask [EdgeTags::SITE]
  end

  desc "Check on the live site what Cloudflare stores"
  task verify: :environment do
    next puts "The public site is off, so nothing is stored." unless Part.on?(:public_site)

    abort "No host to check: APP_HOSTS is empty." if Rails.configuration.x.site_hosts.empty?

    problems = Rails.configuration.x.site_hosts.flat_map { EdgeCheck.new(it).problems }
    abort problems.join("\n") if problems.any?
    puts "Cloudflare stores the public pages and nothing else."
  end
end
