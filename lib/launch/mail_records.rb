require "resolv"

# What the domain says about its mail. Moving the site touches none of it: the mail of the board is at Google.
class Launch::MailRecords
  GOOGLE = /(\A|\.)(google|googlemail)\.com\z/i
  UNTOUCHED = "Moving the site must not change it: put back what was there, with whoever keeps the domain."

  attr_reader :domain

  def self.domain = ApplicationMailer.default[:from].split("@").last

  def initialize(domain: self.class.domain, dns: Resolv::DNS.new(Resolv::DNS::Config.default_config_hash.merge(raise_timeout_errors: true)))
    @domain = domain
    @dns = dns
  end

  def problems
    # Every domain has these, so without them it was not asked, and what is missing says nothing.
    raise Launch::Unreachable, "The records of #{@domain} cannot be read" if ask(@domain, :NS).none?

    [
      ("The mail of #{@domain} does not go to Google any more, so the board gets none. #{UNTOUCHED}" unless mail_at_google?),
      ("#{@domain} does not say any more that Google may send its mail (the SPF record). #{UNTOUCHED}" unless texts(@domain).any? { it.start_with?("v=spf1") && it.include?("include:_spf.google.com") }),
      ("The signature of Google for the mail of #{@domain} is missing (the record google._domainkey). #{UNTOUCHED}" if texts("google._domainkey.#{@domain}").none?),
      ("#{@domain} does not say what to do with false mail in its name (the record _dmarc). Put back the one that says p=none." if texts("_dmarc.#{@domain}").none? { it.start_with? "v=DMARC1" })
    ].compact
  end

  # Without it, what Postmark sends is not recognised as ours.
  def postmark? = ask("pm-bounces.#{@domain}", :CNAME).any? { it.name.to_s == "pm.mtasv.net" }

  private

  def mail_at_google?
    servers = ask(@domain, :MX).map { it.exchange.to_s }
    servers.any? && servers.all? { it.match? GOOGLE }
  end

  def texts(name) = ask(name, :TXT).map { it.strings.join }

  def ask(name, kind)
    @dns.getresources(name, Resolv::DNS::Resource::IN.const_get(kind))
  rescue Resolv::ResolvTimeout
    raise Launch::Unreachable, "The records of #{@domain} do not answer"
  end
end
