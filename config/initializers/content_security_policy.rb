# Scripts come from this site, and from Cloudflare where a form asks whether a person sends it. The page where
# people pay has a stricter policy of its own, and is the only one that lets Stripe in: Open::PaymentsController.
# Stored pages are the same for everybody, so their scripts cannot carry a number that is used once.
Rails.application.config.content_security_policy do |policy|
  policy.script_src :self, :unsafe_inline, "https://challenges.cloudflare.com"
end
