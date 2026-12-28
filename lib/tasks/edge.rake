namespace :edge do
  # It runs where the deploy starts and not on the server, which never gets the key that can change the zone.
  desc "Send the settings and cache rules of config/edge.yml to Cloudflare, with the key in CLOUDFLARE_DEPLOY_TOKEN"
  task apply: :environment do
    token = ENV["CLOUDFLARE_DEPLOY_TOKEN"].presence
    missing = ServiceKeys.missing(CloudflareGateway.keys)
    missing << "CLOUDFLARE_DEPLOY_TOKEN" unless token
    # Without them the public site cannot be on, so there is nothing to store.
    next puts "Nothing sent to Cloudflare. Missing keys: #{missing.join ", "}" if missing.any?

    changes = Rails.application.config_for(:edge).fetch(:changes)
    failed = changes.filter_map do |change|
      CloudflareGateway.current(part: nil).change(change[:path], change[:body], token:, **change.slice(:method))
      nil
    rescue ApplicationGateway::Failure => error
      "#{change[:path]}: #{error.message}"
    end
    abort "Cloudflare did not take #{failed.size} of #{changes.size} settings.\n#{failed.join "\n"}" if failed.any?

    puts "Sent #{changes.size} settings to Cloudflare."
  end

  desc "Purge every public page"
  task purge: :environment do
    EdgePurge.ask [EdgeTags::SITE]
  end

  desc "Check on the live site what Cloudflare stores"
  task verify: :environment do
    next puts "Nothing was checked: the public site is off." unless Part.on?(:public_site)

    abort "No host to check: APP_HOSTS is empty." if Rails.configuration.x.site_hosts.empty?

    hosts = Rails.configuration.x.site_hosts
    problems = [*hosts.flat_map { EdgeCheck.new(it).problems }, *EdgeCheck.problems_with_files(hosts)]
    abort problems.join("\n") if problems.any?
    puts "Cloudflare stores the public pages and files, and a deleted file is gone. Private files were not looked at: this check has no session."
  rescue EdgeCheck::Unreachable => error
    abort "Not checked, because a host does not answer. #{error.message}"
  end
end
