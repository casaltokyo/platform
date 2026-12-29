require "test_helper"
require "support/private_lists"

class PrivatePeopleTest < ActiveSupport::TestCase
  include PrivateLists

  test "who receives the newsletter there receives every subject but the one of the Patufets" do
    counts = import_private contacts: [old_contact("ona")]

    contact = there(:contact, "ona")
    assert_equal ["ona@example.com", "Prova ona", %w[activities classes general]], [contact.email_address, contact.name, contact.subjects.sort]
    assert_equal ["old_site"], contact.subscriptions.map(&:source).uniq
    assert_equal [1, 1], counts.values_at(:contacts_new, :readers_new)
  end

  test "a family that was only tried does not bring the subject of the Patufets" do
    [["ona", true], ["pau", false]].each do |id, test_data|
      Contact.for("#{id}@example.com", name: id, family: Family.create!(test_data:), test_data:).family.children.create!(name: "Pol", birth_date: "2019-05-05", test_data:)
    end
    import_private contacts: [old_contact("ona"), old_contact("pau")]

    assert_equal [%w[activities classes general], %w[activities classes general patufets]], %w[ona pau].map { there(:contact, it).subjects.sort }
  end

  test "who left, complained or cannot be reached there receives nothing" do
    contacts = [old_contact("left", state: "UNSUBSCRIBED"), old_contact("angry", delivery: "SPAM_COMPLAINT"), old_contact("lost", delivery: "BOUNCED"), old_contact("idle", delivery: "INACTIVE"), old_contact("never", state: "NOT_SET")]
    import_private(contacts:)

    assert_equal [[]], contacts.map { there(:contact, it["id"]).subjects }.uniq
    assert_equal %w[asked complaint dead_address dead_address], %w[left angry lost idle].map { there(:contact, it).subscriptions.map(&:left_because).uniq.sole }
    assert_empty there(:contact, "never").subscriptions
  end

  test "another address does not become the main one when that is missing or cannot be read" do
    nameless = old_contact("x", nil, email: nil, others: ["x@example.com"])
    broken = old_contact("pau", email: "res", others: ["pau@example.com"])
    said = old_contact("mar", email: nil).deep_merge("info" => {"emails" => {"items" => [{"email" => "altra@example.com"}, {"email" => "mar@example.com", "primary" => true}]}})
    counts = import_private contacts: [old_contact("ona", email: nil, others: ["ona@example.com"]), broken, said, nameless], email_subscriptions: []

    assert_equal [[], [], %w[mar@example.com]], %w[ona pau mar].map { there(:contact, it).identities.map(&:email_address) }
    assert_not Identity.exists?(email_address: %w[ona@example.com pau@example.com x@example.com altra@example.com])
    assert_equal [3, 1], counts.values_at(:contacts_with_more_addresses, :contacts_without_name_or_address)
  end

  test "one address that left is enough for somebody who has two, also when one of the two lists has it in another width" do
    contacts = {"ona" => "ｓegona@example.com", "pere" => "ａltra@example.com"}.map { |id, other| old_contact(id, others: [other]) }
    left = ["ｓegona@example.com", "altra@example.com"].map { {"email" => it, "subscriptionStatus" => "UNSUBSCRIBED", "deliverabilityStatus" => "VALID"} }
    import_private contacts:, email_subscriptions: [*contacts.pluck("primaryEmail"), *left]

    assert_equal [[], []], %w[ona pere].map { there(:contact, it).subjects }
  end

  test "who left there and is no contact there any more receives nothing here, also when only the census has them" do
    contacts(:merce).subscribe %w[general], source: :site, **Consent.question(:newsletter).to_consent
    left = [contacts(:merce).email_address, "mare@example.com"].map { {"email" => it, "subscriptionStatus" => "UNSUBSCRIBED", "deliverabilityStatus" => "VALID"} }
    answer = {when: "12/9/2024 21:14:05", email: "Ｍare@Example.com ", parent: "Prova Mare", photos: "Sí", child_1: "Prova Gran", birth_date_1: "2019-03-02"}
    import_private files: census(answer), email_subscriptions: left

    assert_empty contacts(:merce).subjects
    mother = there(:census, answer[:when]).contacts.sole
    assert_predicate mother, :family_messages_stopped_at
    assert_not_includes Contact.hearing_of_patufets, mother
  end

  test "an address that is dead there gets nothing here, also when only the census has it" do
    dead = {"email" => "ona2@example.com", "subscriptionStatus" => "SUBSCRIBED", "deliverabilityStatus" => "BOUNCED"}
    import_private files: census(*%w[ona pere].map { answer_of it }), email_subscriptions: [dead]
    assert_equal [false, true], %w[ona pere].map { hears_of_patufets? it }
  end

  test "who left there with another address receives nothing at the one of the census, unless that one reads there" do
    contacts = {"ona" => "VALID", "pere" => "VALID", "rita" => "BOUNCED"}.map { |id, delivery| old_contact(id, state: (delivery == "VALID") ? "UNSUBSCRIBED" : "SUBSCRIBED", delivery:, others: ["#{id}2@example.com"]) }
    reads = {"email" => "pere2@example.com", "subscriptionStatus" => "SUBSCRIBED", "deliverabilityStatus" => "VALID"}
    both = -> { import_private contacts:, files: census(*%w[ona pere rita].map { answer_of it }), email_subscriptions: [*contacts.pluck("primaryEmail"), reads] }
    both.call

    assert_equal [false, true, true], %w[ona pere rita].map { hears_of_patufets? it }
    assert_no_changes(-> { [Contact, Family, Identity, Subscription].map { |model| model.order(:id).map(&:attributes) } }) { both.call }
  end

  test "who was deleted here and comes back does not get the newsletter that they read there" do
    import_private contacts: [old_contact("ona")]
    assert_predicate there(:contact, "ona").subjects, :any?
    there(:contact, "ona").destroy!
    back = Contact.for("ona@example.com")

    import_private contacts: [old_contact("ona")]
    assert_empty back.subjects
  end

  test "a trial contact is not made real by somebody who did not leave" do
    trial = Contact.for("ona2@example.com", test_data: true)
    import_private contacts: [old_contact("ona", others: ["ona2@example.com"])]
    assert_predicate trial.reload, :test_data?
  end

  test "who left there counts for another address also when they are no contact here any more" do
    contact = old_contact("ona", state: "UNSUBSCRIBED", others: ["ona2@example.com"])
    import_private contacts: [contact]
    there(:contact, "ona").destroy!
    parent = Contact.for("ona2@example.com")
    parent.update! family: Family.create!
    parent.family.children.create! name: "Prova Gran", birth_date: "2019-03-02"
    assert_includes Contact.hearing_of_patufets, parent

    import_private contacts: [contact]
    assert_not_includes Contact.hearing_of_patufets, parent
  end

  test "each address is asked about once" do
    contacts = %w[Ona@example.com ona@example.com].map { |email| old_contact(email, email:) }
    import_private contacts:, email_subscriptions: []

    asked = Fake::WixGateway.sent.find { it[:call] == :email_subscriptions }.fetch(:addresses)
    assert_equal ["ona@example.com", *Identity.where.not(contact: nil).where.not(email_address: "ona@example.com").pluck(:email_address)].sort, asked.sort
    assert_not_includes asked, members(:anna).email_address
  end

  test "an answer that leaves out some who wrote to the site stops the import" do
    Fake::WixGateway.totals = {email_subscriptions: 2}
    assert_stops_privately(/has 2 email subscriptions and gave 1/) { import_private contacts: [old_contact("ona")] }
  end

  test "an address that nobody has proved opens nothing" do
    counts = import_private contacts: [old_contact("m", email: "nova@example.com", others: [contacts(:merce).email_address]), old_contact("ona", others: ["segona@example.com"])]

    assert_not_equal contacts(:merce), there(:contact, "m")
    assert_equal [%w[nova@example.com], %w[ona@example.com]], %w[m ona].map { there(:contact, it).identities.map(&:email_address) }
    assert_not Identity.exists?(email_address: "segona@example.com")
    assert_equal 2, counts[:contacts_with_more_addresses]
  end

  test "another address can take a permission away, and never give one" do
    contacts(:merce).subscribe %w[general], source: :site, **Consent.question(:newsletter).to_consent
    merce = contacts(:merce).email_address
    entries = [{"email" => "segona@example.com", "subscriptionStatus" => "SUBSCRIBED", "deliverabilityStatus" => "VALID"}, {"email" => merce, "subscriptionStatus" => "UNSUBSCRIBED", "deliverabilityStatus" => "VALID"}]
    people = [old_contact("ona", state: "NOT_SET", others: ["segona@example.com"]), old_contact("pau", others: [merce])]
    import_private contacts: people, email_subscriptions: entries

    assert_equal [[], [], []], [there(:contact, "ona"), there(:contact, "pau"), contacts(:merce)].map(&:subjects)
    assert_equal %w[asked], contacts(:merce).subscriptions.map(&:left_because).uniq
    assert_predicate there(:contact, "pau"), :family_messages_stopped_at
    # Nor what the families are told, which the other parent still gets.
    assert_equal [contacts(:jordi)], Contact.hearing_of_patufets.where(family: families(:patufet)).to_a
  end

  test "who refuses photos refuses them with every address, until it is lifted" do
    contacts = [old_contact("ona", labels: %w[custom.no-photos], others: [contacts(:merce).email_address])]
    import_private(contacts:)
    assert_predicate contacts(:merce), :refuses_photos?

    PhotoRefusal.where(source: "old_site").find_each { it.update! lifted_at: Time.current }
    assert_no_difference(-> { PhotoRefusal.count }) { import_private(contacts:) }
    assert_not contacts(:merce).refuses_photos?
  end

  test "a refusal that is here already keeps no other address of that person out" do
    jordi, merce = contacts(:jordi, :merce)
    [jordi, merce].each { PhotoRefusal.create! contact: jordi, name: "Jordi", email_address: it.email_address, source: "photo_page" }
    assert_not merce.refuses_photos?

    import_private contacts: [old_contact("j", email: jordi.email_address, labels: %w[custom.no-photos], others: [merce.email_address])]
    assert_predicate contacts(:merce), :refuses_photos?
  end

  test "a second import subscribes nobody who left here, and takes out who left there meanwhile" do
    contacts = [old_contact("ona"), old_contact("pau")]
    import_private(contacts:)
    there(:contact, "ona").leave_newsletter because: :asked
    clear_enqueued_jobs

    assert_nothing_leaves { import_private contacts: [contacts.first, old_contact("pau", state: "UNSUBSCRIBED")] }
    assert_equal [[], []], %w[ona pau].map { there(:contact, it).subjects }
    assert_equal %w[asked], there(:contact, "pau").subscriptions.map(&:left_because).uniq
  end

  test "somebody who left here before the first import stays out" do
    contacts(:merce).subscribe %w[general], source: :site, **Consent.question(:newsletter).to_consent
    contacts(:merce).leave_newsletter because: :complaint
    import_private contacts: [old_contact("m", "Una Altra", email: contacts(:merce).email_address)]

    assert_equal [contacts(:merce), "Mercè Prova", []], there(:contact, "m").then { [it, it.name, it.subjects] }
  end

  test "two contacts with one address are one, and what one of them left counts, in any order" do
    stays, left = %w[SUBSCRIBED UNSUBSCRIBED].map { |state| old_contact(state, email: "u@example.com", state:) }
    [[stays, left], [left, stays]].each do |contacts|
      counts = import_private(contacts:, email_subscriptions: [])
      assert_equal there(:contact, "SUBSCRIBED"), there(:contact, "UNSUBSCRIBED")
      assert_empty there(:contact, "SUBSCRIBED").subjects
      assert_equal 2, counts[:contacts]
      ImportedRecord.where(record_type: "Contact").delete_all
      Contact.find(Identity.find_by!(email_address: "u@example.com").contact_id).destroy!
    end
  end

  test "the label of the photos becomes a refusal, once, and stays lifted" do
    contacts = [old_contact("ona", labels: %w[custom.no-photos]), old_contact("pau", labels: %w[custom.other])]
    2.times { import_private(contacts:) }

    assert_equal [true, false], %w[ona pau].map { there(:contact, it).refuses_photos? }
    refusal = PhotoRefusal.find_by!(contact: there(:contact, "ona"))
    assert_equal ["old_site", "ona@example.com"], [refusal.source, refusal.email_address]
    refusal.update! lifted_at: Time.current
    import_private(contacts:)
    assert_not there(:contact, "ona").refuses_photos?
  end

  test "what somebody only tried here decides nothing, and they stay" do
    ona, pau = %w[ona pau].map { Contact.for("#{it}@example.com", name: "Prova", test_data: true) }
    PhotoRefusal.create! contact: ona, name: "Prova", email_address: "ona@example.com", source: "photo_page", test_data: true
    PhotoRefusal.create! name: "Prova", email_address: "segona@example.com", source: "photo_page", test_data: true
    [ona, pau].each do |contact|
      contact.subscribe %w[general], source: :site, test_data: true, **Consent.question(:newsletter).to_consent
      contact.leave_newsletter because: :asked
    end
    import_private contacts: [old_contact("ona", labels: %w[custom.no-photos], others: ["segona@example.com"]), old_contact("pau", state: "UNSUBSCRIBED")]

    assert_equal [false] * 4, [ona, ona.identity, pau, pau.identity].map { it.reload.test_data }
    assert_equal %w[ona@example.com segona@example.com], PhotoRefusal.where(test_data: false, source: "old_site").map(&:email_address).sort
    assert_equal %w[activities classes general], ona.subjects.sort
    assert_equal [%w[asked]], [pau.subscriptions.where(test_data: false).map(&:left_because).uniq]
  end

  test "a list without that label stops, because nobody would know who refuses" do
    assert_stops_privately(/no label for those who refuse photos/) { import_private contacts: [old_contact("ona")], labels: [] }
  end

  test "who was deleted here does not come back, nor with another contact of the same address" do
    import_private contacts: [old_contact("ona")]
    there(:contact, "ona").destroy!
    counts = import_private contacts: [old_contact("ona"), old_contact("nova", email: "ona@example.com")]

    assert_not Identity.exists?(email_address: "ona@example.com")
    assert_equal [2, 0], counts.values_at(:contacts_deleted_here, :contacts_new)
  end

  test "a refusal of photos is kept also of whoever was deleted here, once" do
    import_private contacts: [old_contact("ona")]
    there(:contact, "ona").destroy!
    2.times { import_private contacts: [old_contact("ona", labels: %w[custom.no-photos]), old_contact("nova", nil, email: "ona@example.com", others: %w[n@example.com], labels: %w[custom.no-photos])] }

    assert_equal [["n@example.com", "n@example.com", nil], ["ona@example.com", "Prova ona", nil]], PhotoRefusal.where(source: "old_site").order(:email_address).map { [it.email_address, it.name, it.contact] }
    assert_not Identity.exists?(email_address: %w[ona@example.com n@example.com])
  end

  test "a contact that was joined with another one is found in that one" do
    import_private contacts: [old_contact("ona")]
    Contact::Merge.new(contacts(:roger), there(:contact, "ona")).call

    assert_equal 1, import_private(contacts: [old_contact("ona")])[:contacts_same]
    assert_equal contacts(:roger), there(:contact, "ona")
  end

  test "names, phones and languages come as they are, and what is no phone is counted" do
    counts = import_private contacts: [old_contact("a", "花子 試験", locale: "ja-JP", phone: "090 0000 0000"), old_contact("b", phone: "trucar al vespre", locale: "en-US"), old_contact("c", "", email: nil)]

    assert_equal ["試験 花子", "090 0000 0000", "ja"], there(:contact, "a").then { [it.name, it.phone, it.language] }
    assert_equal [nil, nil], there(:contact, "b").then { [it.phone, it.language] }
    assert_equal [1, 1], counts.values_at(:phones_left_out, :contacts_without_name_or_address)
  end

  test "a number that is not the one of the old site stops before anything is kept" do
    Fake::WixGateway.totals = {contacts: 3}
    assert_stops_privately(/\AThe old site has 3 contacts and gave 1\z/) { import_private contacts: [old_contact("ona")] }
  end

  test "a wrong one is named by its number" do
    assert_stops_privately(/\AContact number 2: Contact name too_long\z/) { import_private contacts: [old_contact("ona"), old_contact("pau", "Prova #{"a" * 100}")] }
    assert_stops_privately(/\AContact number 1 cannot be read \(NoMethodError\)\z/) { import_private contacts: [old_contact("ona").merge("info" => {"name" => "Prova"})] }
  end

  private

  def answer_of(id) = {when: "12/9/2024 21:14:05 #{id}", email: "#{id}2@example.com", parent: "Prova", photos: "Sí", child_1: "Prova #{id}", birth_date_1: "2019-03-02"}
  def parent_of(id) = there(:census, answer_of(id)[:when]).contacts.sole
  def hears_of_patufets?(id) = Contact.hearing_of_patufets.exists?(parent_of(id).id)
end
