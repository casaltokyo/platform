# Links that open something carry a secret in their address, and the page to pay runs a script of Stripe, which can
# read where the visitor came from. For all pages, because Turbo keeps the policy of the first one that was opened.
Rails.application.config.action_dispatch.default_headers["Referrer-Policy"] = "strict-origin"
