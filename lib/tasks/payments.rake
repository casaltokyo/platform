namespace :payments do
  desc "Ask Stripe itself to take, end and give back payments, with the test keys"
  task try: :environment do
    # Also away from the server: the stand-in would prove nothing.
    before = Rails.configuration.x.live_services
    Rails.configuration.x.live_services = true
    missing = ServiceKeys.missing(StripeGateway.keys)
    abort "Nothing was asked. Missing keys: #{missing.join ", "}" if missing.any?
    abort "Nothing was asked: these are not the test keys." unless StripeGateway.test?
    PaymentsTrial.run
  ensure
    Rails.configuration.x.live_services = before
  end

  desc "Tell Stripe the addresses of the site, without which Apple Pay and Google Pay do not show"
  task register_addresses: :environment do
    missing = ServiceKeys.missing(StripeGateway.keys)
    next puts "Stripe was told nothing. Missing keys: #{missing.join ", "}" if missing.any?

    added = Rails.configuration.x.site_hosts.select { StripeGateway.current(part: nil).register it }
    puts "Stripe knows the addresses of the site. New: #{added.size}."
  end

  desc "In development, where nothing of Stripe answers: the last payment that somebody began has gone through"
  task arrive: :environment do
    abort "Only in development." unless Rails.env.development?
    payment = Payment.money_open.order(:created_at).last or abort "No payment has begun."
    payment.succeed received_at: Time.current, stripe_id: payment.stripe_id
    puts "Paid: #{payment.amount} yen."
  end
end
