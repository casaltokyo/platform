# A part of the private import. What it finds wrong is named by its place in the list, because the output and the
# errors must hold nothing about anybody.
class Wix::Private::Step
  Stopped = Wix::Counted::Stopped

  def initialize(rows:, counts:, test_data:)
    @rows, @counts, @test_data = rows, counts, test_data
  end

  private

  # The message of any other error can quote what it could not read, so only its class is told.
  def each_numbered(list, name)
    list.each.with_index(1) do |item, number|
      yield item, number
    rescue Stopped
      raise
    rescue ActiveRecord::RecordInvalid => error
      raise Stopped, "#{name} number #{number}: #{error.record.model_name} #{error.record.errors.map { "#{it.attribute} #{it.type}" }.join(", ")}", cause: nil
    rescue => error
      raise Stopped, "#{name} number #{number} cannot be read (#{error.class})", cause: nil
    end
  end

  # Somebody can have tried the site with the address that they have in the old one.
  def real(contact) = contact.tap { it.keep_for_good if it.test_data && !@test_data }

  # What was only a trial decides nothing for somebody real.
  def decisions(records) = @test_data ? records : records.where(test_data: false)

  def row(kind, id) = @rows["#{kind} #{id}"]

  # A record that is nil was deleted here, and does not come back.
  def keep(kind, id, record)
    @rows["#{kind} #{id}"] = ImportedRecord.create!(source: "wix", outside_id: "#{kind} #{id}", record:, test_data: @test_data)
  end

  def email_in(text)
    Identity.normalize_value_for(:email_address, text.to_s).then { it if it.match?(URI::MailTo::EMAIL_REGEXP) && it.length <= Identity::LONGEST_ADDRESS }
  end

  # In Japanese the family name comes first, but not in names written in our letters.
  def full_name(given, family)
    names = [given, family].compact_blank
    names.reverse! if names.any? && names.none?(/\p{Latin}/)
    names.join(" ").presence
  end
end
