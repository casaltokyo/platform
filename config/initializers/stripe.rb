# A row of ours decides when to try again. A second try by the gem would keep a visitor waiting.
Stripe.max_network_retries = 0
Stripe.open_timeout = 10
Stripe.read_timeout = 25
Stripe.enable_telemetry = false
