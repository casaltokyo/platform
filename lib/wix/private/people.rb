# The contacts of the old site, with what each of them allowed. A permission only goes down: whoever left the
# newsletter, complained or has an address that sends mail back receives nothing, on whichever side it happened.
class Wix::Private::People < Wix::Private::Step
  # Whoever does not want to be in photos had this label there, in both languages.
  REFUSES_PHOTOS = /No dono permís|写真撮影の不許/
  # The strongest first.
  REASONS_TO_LEAVE = %w[complaint asked dead_address]
  EVERYBODY_READS = Subscription::SUBJECTS - %w[patufets]

  Person = Data.define(:number, :id, :main, :addresses, :name, :phone, :language, :refuses_photos)

  def bring(contacts, labels:)
    refusal = labels.select { it.fetch("displayName").match? REFUSES_PHOTOS }.pluck("key")
    raise Stopped, "The old site has no label for those who refuse photos" if refusal.empty? && contacts.any?

    people, @primary_states = [], Hash.new { |all, address| all[address] = [] }
    each_numbered(contacts, "Contact") { |contact, number| people << read(contact, number, refusal) }
    gone, here = people.partition { row(:contact, it.id)&.deleted? }
    @gone_ids, @gone_addresses = gone.to_set(&:id), gone.flat_map(&:addresses).to_set
    @counts[:contacts_deleted_here] = gone.size
    @people, @everybody = here, people
    each_numbered(gone, "Contact that was deleted here,") { |person| refuse_photos_of_addresses person }
    each_numbered(here, "Contact") { |person| bring_person person }
  end

  # Nil when the person was deleted here, or cannot be known.
  def find(id: nil, addresses: [], **attributes)
    return if gone?(id:, addresses:)
    return row(:contact, id).record if id && row(:contact, id)
    return if addresses.empty?

    known_by(addresses) || Contact.create!(email_address: addresses.first, test_data: @test_data, **attributes).tap { @counts[:contacts_only_in_sales] += 1 }
  end

  def gone?(id: nil, addresses: []) = @gone_ids.include?(id) || addresses.any? { @gone_addresses.include? it }

  def known_by(addresses) = Identity.where(email_address: addresses).where.not(contact: nil).in_order_of(:email_address, addresses).first&.contact&.then { real it }

  # After the families, which say who reads about the Patufets.
  def subscribe(subscriptions)
    states = Hash.new { |all, address| all[address] = [] }
    each_numbered(subscriptions, "Subscription") { |one, _| email_in(one.fetch("email"))&.then { states[it] << state_of(one) } }
    @primary_states.each { |address, told| states[address].concat told }

    addresses = Hash.new { |all, contact| all[contact] = contact.identities.map(&:email_address) }
    @people.each { |person| addresses[Contact.find(row(:contact, person.id).record_id)] |= person.addresses }
    # Whoever left with another address left too, also when it is the one of somebody else by now. Only leaving counts for
    # somebody who is no contact there: they can have been deleted here, and have come back without asking for it.
    states.each { |address, told| known_by([address])&.then { addresses[it] } if told.intersect?(REASONS_TO_LEAVE) }
    # Whoever decided to leave left with every address that they had there, also one that the census gave to another
    # contact, but for one that reads there. That an address is dead is not carried to another contact.
    @everybody.each do |person|
      left = person.addresses.select { states.fetch(it, []).intersect? Subscription::DECISIONS }
      next if left.empty?

      person.addresses.reject { states.fetch(it, []).include? "reads" }.filter_map { known_by [it] }.each { addresses[it] |= left }
    end

    rows = addresses.flat_map do |contact, all|
      reason = (REASONS_TO_LEAVE & all.flat_map { states.fetch(it, []) }).first
      # Only an address of theirs can say that they want it.
      reason ? leave(contact, reason) : read_from_now(contact, contact.identities.flat_map { states.fetch(it.email_address, []) })
    end
    # With its callbacks, each of them would tell Postmark something.
    Subscription.insert_all! rows if rows.any?
  end

  private

  def read(contact, number, refusal)
    info = contact.fetch("info", {})
    primary = email_in(contact.dig("primaryEmail", "email"))
    @primary_states[primary] << state_of(contact.fetch("primaryEmail")) if primary
    listed = info.dig("emails", "items").to_a
    main = primary || listed.find { it["primary"] }&.then { email_in it["email"] }
    Person.new(number:, id: contact.fetch("id"), main:, addresses: [main, *listed.map { email_in it["email"] }].compact.uniq, name: full_name(*info.fetch("name", {}).values_at("first", "last")),
      phone: phone_in(info), language: info["locale"].to_s[/\A(ca|ja)\b/], refuses_photos: (info.dig("labelKeys", "items").to_a & refusal).any?)
  end

  def phone_in(info)
    phone = Contact.normalize_value_for(:phone, info.dig("phones", "items").to_a.first&.fetch("phone").to_s)
    return phone if phone.nil? || phone.match?(Contact::PHONE)

    @counts[:phones_left_out] += 1
    nil
  end

  def bring_person(person)
    known = row(:contact, person.id)
    contact = known&.record || new_contact(person) or return
    keep :contact, person.id, contact unless known
    @counts[known ? :contacts_same : :contacts_new] += 1
    refuse_photos contact, person if person.refuses_photos
  end

  def new_contact(person)
    if gone?(addresses: person.addresses)
      # Their orders can have another address, which is also theirs unless somebody here has it, or comes later with it.
      @gone_ids << person.id
      of_others = @people.excluding(person).filter_map(&:main)
      @gone_addresses.merge person.addresses.reject { known_by([it]) || of_others.include?(it) }
      left_out person, :contacts_deleted_here
    elsif person.main.nil? && person.name.nil? then left_out person, :contacts_without_name_or_address
    else
      # An address opens what a contact has here, and nobody there has proved that the others are of the same person.
      # Those only count against a permission: who left the newsletter, and who refuses photos.
      @counts[:contacts_with_more_addresses] += 1 if (person.addresses - [person.main]).any?
      attributes = {name: person.name, phone: person.phone, language: person.language, test_data: @test_data}
      person.main ? real(Contact.for(person.main, **attributes)) : Contact.create!(**attributes)
    end
  end

  def left_out(person, reason)
    @counts[reason] += 1
    @people -= [person]
    refuse_photos_of_addresses person
    nil
  end

  # One that was lifted here stays lifted, and each address is looked at by itself.
  def refuse_photos(contact, person)
    unless decisions(contact.all_photo_refusals).exists?
      PhotoRefusal.create!(contact:, name: contact.label, email_address: contact.email_address, source: "old_site", test_data: @test_data)
      @counts[:photo_refusals] += 1
    end
    refuse_photos_of_addresses person, except: contact.identities.map(&:email_address), name: contact.label
  end

  # A refusal outlives its contact, so it is also written down for whoever has no contact here.
  def refuse_photos_of_addresses(person, except: [], name: person.name)
    return unless person.refuses_photos

    (person.addresses - except).each { PhotoRefusal.create!(name: name || it, email_address: it, source: "old_site", test_data: @test_data) unless refused_already?(it) }
  end

  # A refusal that belongs to a contact says nothing about whoever else has that address by now.
  def refused_already?(address)
    owner = known_by([address])
    decisions(owner ? owner.all_photo_refusals : PhotoRefusal.where(contact: nil, email_address: address)).exists?
  end

  def state_of(entry)
    delivery, status = entry.values_at("deliverabilityStatus", "subscriptionStatus")
    if delivery == "SPAM_COMPLAINT" then "complaint"
    elsif status == "UNSUBSCRIBED" then "asked"
    elsif delivery.in?(%w[BOUNCED INACTIVE]) then "dead_address"
    elsif status == "SUBSCRIBED" then "reads"
    end
  end

  # Nobody is written to without a current one. Whoever has none keeps that they left, for when two contacts become one.
  def leave(contact, reason)
    @counts[:"readers_out_#{reason}"] += 1
    # What the families are told came with the newsletter there. Somebody can be of a family only later.
    contact.stop_family_messages
    left = {left_at: Time.current, left_because: reason}
    contact.subscriptions.current.update_all(updated_at: Time.current, **left)
    decisions(contact.subscriptions).none? ? subjects_of(contact).map { subscription(contact, it, **left) } : []
  end

  # Whoever has one here, also one that they left, has decided already.
  def read_from_now(contact, states)
    return [] unless states.include?("reads") && contact.identity && decisions(contact.subscriptions).none?

    @counts[:readers_new] += 1
    subjects_of(contact).map { subscription(contact, it, left_at: nil, left_because: nil) }
  end

  def subjects_of(contact) = decisions(Child.where(family: contact.family_id)).exists? ? Subscription::SUBJECTS : EVERYBODY_READS

  def subscription(contact, subject, **left)
    {id: SecureRandom.uuid_v7(extra_timestamp_bits: 12), contact_id: contact.id, subject:, source: "old_site", test_data: @test_data, **left}
  end
end
