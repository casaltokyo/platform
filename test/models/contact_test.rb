require "test_helper"

class ContactTest < ActiveSupport::TestCase
  setup { @merce = contacts(:merce) }

  test "an address that is typed gives the contact it belongs to, and changes nothing of it" do
    assert_no_difference -> { Contact.count } do
      assert_equal @merce, Contact.for(" MERCE@work.example.com ", name: "Algú", language: "ja")
    end
    assert_equal ["Mercè Prova", "ca"], @merce.reload.then { [it.name, it.language] }

    created = Contact.for("nova@example.com", name: "Nova Prova", language: "ja")
    assert_equal ["nova@example.com", "Nova Prova", "ja"], [created.email_address, created.name, created.language]
    assert_equal created, Identity.find_by!(email_address: "nova@example.com").contact
  end

  test "one can have a phone and no address, or an address and no name, but not neither" do
    assert Contact.create!(name: "Pere Prova", phone: "+81 90 0000 0000").persisted?
    assert_equal "jordi@example.com", contacts(:jordi).label
    assert_not Contact.new(phone: "090-0000-0000").valid?
  end

  test "the name and the phone are encrypted in the database" do
    stored = Contact.connection.select_rows("SELECT name, phone FROM contacts WHERE id = '#{@merce.id}'").sole

    assert_equal ["Mercè Prova", "090-0000-0000"], [@merce.name, @merce.phone]
    stored.each { assert_match(/\A{"p":/, it) }
  end

  test "a search finds a name without its accents, a phone, any of the addresses, and what they do" do
    {"merce prova" => %i[merce], "09000000000" => %i[merce], "work.example" => %i[merce], "professorat" => %i[roger], "familia" => %i[merce jordi], "ningú" => []}.each do |text, found|
      assert_equal found.map { contacts(it) }.sort_by(&:id), Contact.search(text).sort_by(&:id), text
    end
  end

  test "a corrected address takes the place of the wrong one, which no longer opens anything" do
    @merce.update! email_address: "merce.prova@example.com"

    assert_equal %w[merce.prova@example.com merce@work.example.com], @merce.identities.map(&:email_address).sort
    assert_not Identity.exists?(email_address: "merce@example.com")
  end

  test "an address that the person has already becomes the main one, and the other stays" do
    @merce.update! email_address: "merce@work.example.com"

    assert_equal "merce@work.example.com", @merce.reload.email_address
    assert_equal ["merce@example.com"], @merce.other_identities.map(&:email_address)
  end

  test "when the main address is cleared, another one of the person takes its place" do
    @merce.update! email_address: ""

    assert_equal "merce@work.example.com", @merce.reload.email_address
    assert_equal [identities(:merce_work)], @merce.identities.to_a
    @merce.update! email_address: ""
    assert_equal [nil, []], [@merce.reload.email_address, @merce.identities.to_a]
  end

  test "the main address of somebody without a name can be cleared while there is another" do
    jordi = contacts(:jordi)
    jordi.add_address "jordi@work.example.com"
    assert jordi.update(email_address: "")
    assert_equal "jordi@work.example.com", jordi.reload.email_address
    assert_not Identity.exists?(email_address: "jordi@example.com")

    assert_not jordi.update(email_address: "")
    assert_equal "jordi@work.example.com", jordi.reload.email_address
  end

  test "a corrected address does not hide who opened the data of a child" do
    jordi = contacts(:jordi)
    AccessRecord.keep [children(:pau)], member: nil, identity: jordi.identity, personal_link: nil, exported: false
    jordi.update! email_address: "jordi.prova@example.com"

    assert_equal "jordi@example.com", AccessRecord.sole.who

    families(:patufet).update! contacts: [contacts(:merce)]
    Contact::Merge.new(contacts(:roger), jordi.reload).call
    contacts(:roger).reload.destroy!
    assert_nil AccessRecord.sole.who, "a contact that is deleted leaves no address"
  end

  test "who opened a child with a personal link stays when an address is corrected" do
    link = PersonalLink.create!(task: "children_list", subject: families(:patufet), person: "Dolors", expires_at: 1.day.from_now, added_by: members(:anna))
    AccessRecord.keep [children(:pau)], member: nil, identity: identities(:jordi), personal_link: link, exported: false
    contacts(:jordi).update! email_address: "jordi.prova@example.com"

    assert_equal "Dolors", AccessRecord.sole.who
  end

  test "nobody takes the address of somebody else" do
    assert_not @merce.update(email_address: "jordi@example.com")
    assert_equal %i[taken], @merce.errors.map(&:type)
    assert_not Contact.find(@merce.id).add_address("jordi@example.com")
    assert_equal contacts(:jordi), identities(:jordi).reload.contact
  end

  test "another address is added and removed, and the main one stays" do
    assert @merce.add_address("merce@third.example.com")
    assert_not @merce.add_address("no")
    @merce.remove_address identities(:merce_work).id
    @merce.remove_address identities(:merce).id

    assert_equal %w[merce@example.com merce@third.example.com], @merce.reload.identities.map(&:email_address).sort
    assert_not Identity.exists?(identities(:merce_work).id)
  end

  test "a refusal that came with an address stays with the person when the address is removed or corrected" do
    %w[merce@work.example.com merce@example.com].each { PhotoRefusal.create! name: "Mercè Prova", email_address: it, source: "photo_page" }
    @merce.remove_address identities(:merce_work).id
    @merce.update! email_address: "merce.prova@example.com"

    assert_equal 2, @merce.photo_refusals.photo_page.count
    assert @merce.refuses_photos?
  end

  test "correcting a mistyped address leaves its owner the refusal that came from it" do
    PhotoRefusal.create! name: "Marta Prova", email_address: "marta@example.com", source: "photo_page"
    @merce.update! email_address: "marta@example.com"
    @merce.update! email_address: "merce@example.com"

    assert Contact.for("marta@example.com", name: "Marta Prova").refuses_photos?
  end

  test "a member of the board keeps the access when the contact is deleted" do
    contact = Contact.for("anna@example.com", name: "Anna Prova")
    assert_includes contact.reload.kinds, "Junta"
    contact.destroy!

    assert_equal members(:anna), identities(:anna).reload.member
    assert_nil identities(:anna).contact_id
  end

  test "a refusal of photos outlives the contact, and is found again by the address" do
    @merce.photo_refusals.create! name: "Mercè Prova", source: "sign_up"
    @merce.destroy!

    assert_not Identity.exists?(email_address: "merce@work.example.com")
    assert_equal [["Mercè Prova", "merce@example.com", nil], ["Mercè Prova", "merce@work.example.com", nil]],
      PhotoRefusal.sign_up.map { [it.name, it.email_address, it.contact_id] }.sort_by(&:second)
    %w[merce@example.com merce@work.example.com].each { assert Contact.for(it, name: "Mercè").refuses_photos? }
  end

  test "a refusal of the person stays with the address that is corrected, once" do
    @merce.photo_refusals.create! name: "Mercè Prova", email_address: "merce@example.com", source: "message"
    %w[merce.nova@example.com merce@example.com merce.nova@example.com].each { @merce.update! email_address: it }

    assert_equal [@merce.id, nil], PhotoRefusal.where(email_address: "merce@example.com").order(:id).map(&:contact_id)
    assert Contact.for("merce@example.com", name: "Mercè").refuses_photos?
  end

  test "every address that leaves keeps the refusal" do
    @merce.photo_refusals.create! name: "Mercè Prova", source: "sign_up"
    @merce.remove_address identities(:merce_work).id
    %w[merce.nova@example.com merce.prova@example.com].each { @merce.update! email_address: it }

    assert @merce.refuses_photos?
    %w[merce@work.example.com merce@example.com merce.nova@example.com].each { assert Contact.for(it, name: "Mercè").refuses_photos?, it }
  end

  test "a refusal that waits at the new address holds for the one before too" do
    PhotoRefusal.create! name: "Mercè Prova", email_address: "merce.nova@example.com", source: "photo_page"
    @merce.update! email_address: "merce.nova@example.com"

    assert Contact.for("merce@example.com", name: "Mercè").refuses_photos?
  end

  test "a refusal kept under an address that the person no longer has is found by the new one" do
    @merce.photo_refusals.create! name: "Mercè Prova", email_address: "before@example.com", source: "message"
    @merce.destroy!

    assert Contact.for("merce@example.com", name: "Mercè").refuses_photos?
  end

  test "a lifted refusal does not come back when the contact is deleted" do
    refusal = @merce.photo_refusals.create!(name: "Mercè Prova", source: "sign_up")
    refusal.lift by: members(:anna)
    assert_no_changes(-> { refusal.reload.lifted_at }) { travel(1.day) { refusal.lift by: members(:anna) } }
    @merce.destroy!

    assert_not Contact.for("merce@example.com", name: "Mercè").refuses_photos?
  end

  test "a refusal that stands covers also the address of one that was lifted" do
    PhotoRefusal.create!(name: "Mercè Prova", email_address: "merce@work.example.com", source: "photo_page").lift by: members(:anna)
    @merce.photo_refusals.create! name: "Mercè Prova", source: "message"
    @merce.destroy!

    assert Contact.for("merce@work.example.com", name: "Mercè").refuses_photos?
  end

  test "one that came with a second address outlives the contact too" do
    PhotoRefusal.create! name: "Mercè Prova", email_address: "merce@work.example.com", source: "photo_page"
    assert @merce.refuses_photos?
    @merce.destroy!

    assert_equal %w[merce@example.com merce@work.example.com], PhotoRefusal.photo_page.map(&:email_address).sort
  end

  test "the children stay while the family has an adult, and are deleted with the last one" do
    @merce.destroy!
    assert_equal 2, families(:patufet).children.count

    assert contacts(:jordi).last_of_family?
    contacts(:jordi).destroy!
    assert_equal [0, 0], [Child.count, Family.count]
  end
end
