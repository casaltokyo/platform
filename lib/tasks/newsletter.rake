namespace :newsletter do
  # It can be run again: it adds only what is missing.
  desc "Make the streams of the newsletter in Postmark, one for each subject, with their webhooks"
  task prepare_postmark: :environment do
    gateway = PostmarkGateway.current(part: nil)
    hook = Rails.application.routes.url_helpers.hooks_postmark_url(**ActionMailer::Base.default_url_options)
    Subscription::SUBJECTS.each do |subject|
      id = PostmarkGateway.stream_of(subject)
      made = gateway.prepare_stream(id, name: "Butlletí: #{Subscription.name_of(subject, locale: :ca)}", hook:)
      puts "#{id}: #{made.any? ? "made #{made.join(" and ")}" : "nothing was missing"}"
    end
  end
end
