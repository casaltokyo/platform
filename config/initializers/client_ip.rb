# A visitor can write any address in these headers. The proxy in front adds the true one at the end
# of X-Forwarded-For. Without the first line a Forwarded header would win over it, and with the
# check on, a false Client-IP header would end in an error page.
Rack::Request.forwarded_priority = [:x_forwarded]
Rails.application.config.action_dispatch.ip_spoofing_check = false
