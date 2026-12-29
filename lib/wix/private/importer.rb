# Brings what is not public from the old site: people, families, sales and messages. It brings everything or nothing,
# and can run again. It says how many, and never who.
class Wix::Private::Importer
  include Wix::Counted

  LISTS = {contacts: "id", labels: "key", events: "id", event_orders: "orderNumber", plan_orders: "id", shop_orders: "id", payments: "transactionId", submissions: "id"}

  def initialize(gateway:, folder: Wix::Folder.new, test_data: false, say: ->(_) {})
    @gateway, @folder, @test_data, @say = gateway, folder, test_data, say
    @counts = Hash.new(0)
  end

  def run
    lists = LISTS.to_h { |name, key| [name, read(name, key:)] }
    lists[:email_subscriptions] = read(:email_subscriptions, addresses_to_ask_about(lists[:contacts]), key: "email")
    EdgeTags.set(importing: true) do
      ApplicationRecord.transaction { EdgePurge.once_for_everything { bring(**lists) } }
    end
    @counts
  end

  private

  def read(name, *, key:) = whole(name, *, key:).tap { @say["Read #{it.size} #{name.to_s.humanize(capitalize: false)}"] }

  # Somebody can have left there and be no contact there any more, so everybody who can get a message from here is
  # asked about too. The old site does not find an address in letters of another width, so each is asked about as the
  # platform writes it, and those of the contacts also as they are there.
  def addresses_to_ask_about(contacts)
    there = contacts.flat_map { |contact| [contact.dig("primaryEmail", "email"), *contact.dig("info", "emails", "items").to_a.pluck("email")] }
    ours = [*there, *@folder.census.pluck("email")].map { Identity.normalize_value_for :email_address, it }
    [*there.compact.map(&:downcase), *ours, *Identity.where.not(contact: nil).pluck(:email_address)].compact_blank.uniq
  end

  def bring(contacts:, labels:, email_subscriptions:, submissions:, **sales)
    people, families, sold, messages = [Wix::Private::People, Wix::Private::Families, Wix::Private::Sales, Wix::Private::Messages].map { it.new(rows:, counts: @counts, test_data: @test_data) }
    people.bring contacts, labels: labels
    families.bring @folder.census, people: people
    people.subscribe email_subscriptions
    sold.bring(**sales, folder: @folder, people:)
    messages.bring submissions, fields: @folder.form_fields, people:
  end

  def rows = @_rows ||= ImportedRecord.wix.where(language: nil).includes(:record).index_by(&:outside_id)
end
