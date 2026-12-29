# What the platform has to do well by itself before anybody comes.
class Launch::Check
  # Invented people of the tests and of the instructions have these.
  INVENTED = /@([^@]+\.)?example\.(com|net|org)\z/

  def initialize(host, other_addresses: [], mail_records: Launch::MailRecords.new)
    @host = host
    @other_addresses = other_addresses
    @mail_records = mail_records
  end

  # Of the live address only when visitors can see it.
  def problems = [*parts, *invented, *(live if Part.on?(:public_site)), *@mail_records.problems]

  # For information: a part can be off because the board wants it.
  def summary
    on, off = Part.list.partition(&:on?).map { |parts| parts.map(&:label).sort.join(", ").presence || "none" }
    ["Parts that are on: #{on}.", "Parts that are off: #{off}."]
  end

  private

  def parts
    [
      ("The part \"#{Part[:public_site].label}\" is off, so the pages of visitors were not looked at. Switch it on under \"Parts\" in the workspace." unless Part.on?(:public_site)),
      *Part.without_keys.map { "The part \"#{it.label}\" is on without its keys (#{it.missing_keys.join ", "}). Put them in with bin/service_key, or switch it off." }
    ].compact
  end

  def invented
    counts = TestData.counts
    rows = "There is invented data left: #{counts.map { |table, count| "#{table.humanize(capitalize: false)} #{count}" }.join(", ")}. Delete it with #{Launch.command "test_data:delete"}." if counts.any?
    members = Member.current.includes(:identity).select { it.email_address.to_s.match?(INVENTED) && !it.test_data }
    [rows, *members.map { "#{it.name} is an invented member who can enter the workspace. Remove them under \"Membres\"." }].compact
  end

  def live = [*Launch::OldAddresses.new(@host, others: @other_addresses).problems, *Launch::PageLinks.new(@host).problems, *Launch::HomeWeight.new(@host).problems, *stored]

  def stored
    EdgeCheck.new(@host).problems.map { "Cloudflare does not treat this page as it has to: #{it}. Repeat the last deploy, which sends Cloudflare its rules. If it says the same again, tell whoever maintains the platform." }
  rescue EdgeCheck::Unreachable => error
    raise Launch::Unreachable, error.message
  end
end
