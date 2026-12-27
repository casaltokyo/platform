require "test_helper"

class MemberTest < ActiveSupport::TestCase
  test "the first member needs nobody to add them" do
    member = Member.create!(name: "Dolors Prova", email_address: "Dolors@example.com")

    assert_equal ["dolors@example.com", nil], [member.email_address, member.added_by]
    assert_equal member, Identity.find_by!(email_address: "dolors@example.com").member
  end

  test "an address that signs in already can become a member's" do
    Member.create! name: "Carla Prova", email_address: "carla@example.com"

    assert_predicate identities(:carla).member, :present?
    assert_equal 1, Identity.where(email_address: "carla@example.com").count
  end

  test "a member has a name and a valid address that no other member has" do
    ["", "anna", "Anna@example.com", "#{"a" * 243}@example.com"].each do |email_address|
      member = Member.new(name: "Prova", email_address:)
      assert_not member.save, email_address
      assert_equal [:email_address], member.errors.attribute_names
    end
    [" ", "a" * 101].each { |name| assert_not Member.new(name:, email_address: "dolors@example.com").save }
  end

  test "a member who was removed a moment ago adds nobody" do
    bernat = members(:bernat)
    Member.find(bernat.id).remove by: members(:anna)

    assert_raises(ActiveRecord::RecordNotFound) { Member.create! name: "Dolors Prova", email_address: "dolors@example.com", added_by: bernat }
    assert_not Member.address?("dolors@example.com")
  end

  test "the longest address of a member is one that the sign-in form accepts" do
    assert Member.new(name: "Prova", email_address: "#{"a" * 242}@example.com").save
  end

  test "a removal closes everything the person had open and says who did it" do
    identity = identities(:bernat)
    identity.sessions.create! opened_by: :email
    identity.passkeys.create! webauthn_id: "1", public_key: "1", sign_count: 0
    access_code = AccessCode.ask(identity.email_address)

    assert members(:bernat).remove(by: members(:anna))

    assert_equal members(:anna), members(:bernat).reload.removed_by
    assert_nil identity.reload.member
    assert_empty identity.sessions + identity.passkeys
    assert_nil AccessCode.from_link(access_code.secret)
  end

  test "somebody who was removed can be added again" do
    members(:bernat).remove by: members(:anna)
    again = Member.create!(name: "Bernat Prova", email_address: "bernat@example.com", added_by: members(:anna))

    assert_equal again, identities(:bernat).member
    assert_equal [members(:bernat)], Member.removed
  end

  test "nobody removes themselves" do
    assert_not members(:anna).remove(by: members(:anna))
    assert_nil members(:anna).reload.removed_at
  end

  test "of two members who remove each other at the same moment, one stays" do
    anna, bernat = Member.find(members(:anna).id), Member.find(members(:bernat).id)

    assert members(:bernat).remove(by: members(:anna))
    assert_not anna.remove(by: bernat)
    assert_equal [anna], Member.current
  end

  test "a second removal does not change who did the first" do
    dolors = Member.create!(name: "Dolors Prova", email_address: "dolors@example.com")
    copy = Member.find(members(:bernat).id)

    assert members(:bernat).remove(by: members(:anna))
    assert_not copy.remove(by: dolors)
    assert_equal members(:anna), copy.reload.removed_by
  end
end
