require "test_helper"

class ContactMergeTest < ActiveSupport::TestCase
  setup do
    @kept = Contact.create!(name: "Roger P.", email_address: "roger@example.com", roles: %w[volunteer])
    @other = contacts(:roger)
    @other.update! phone: "03-0000-0000", language: "ja", email_address: "roger@work.example.com"
  end

  test "what one says stays, and the other fills in what is missing" do
    join

    assert_equal ["Roger P.", "03-0000-0000", "ja", %w[teacher volunteer], "roger@example.com"], [@kept.name, @kept.phone, @kept.language, @kept.roles, @kept.email_address]
    assert_equal %w[roger@example.com roger@work.example.com], @kept.identities.map(&:email_address).sort
    assert_not Contact.exists?(@other.id)
  end

  test "the refusal of photos of either one wins" do
    assert_not @kept.refuses_photos?
    join
    assert @kept.refuses_photos?

    another = Contact.create!(name: "Roger P.")
    Contact::Merge.new(another, @kept).call
    assert another.reload.refuses_photos?
  end

  test "what one accepted belongs to the one that stays" do
    Consent.give @other, Consent.missing(:data_abroad), answer: Consent.read_in(Consent.missing(:data_abroad)), form: "sign_up"
    join

    assert_equal %w[data_abroad], @kept.consents.map { it.sentence.purpose }
  end

  test "what the old site called a family that is joined with another belongs to the one that stays" do
    [@kept, @other].each { it.update! family: Family.new }
    row = ImportedRecord.create!(source: "wix", outside_id: "census x", record: @other.family)
    join

    assert_equal [@kept.reload.family, nil], [row.reload.record, row.deleted_at]
  end

  test "one without a main address takes that of the other" do
    kept = Contact.create!(name: "Roger")
    Contact::Merge.new(kept, @other).call

    assert_equal "roger@work.example.com", kept.reload.email_address
    assert_equal ["roger@work.example.com"], kept.identities.map(&:email_address)
  end

  test "the newsletter goes on to the address where it arrives" do
    read = Consent.question(:newsletter).to_consent
    @kept.subscribe %w[general], source: :site, **read
    @kept.leave_newsletter because: :dead_address
    @other.subscribe %w[general], source: :site, **read
    join

    assert_equal "roger@work.example.com", @kept.email_address
    assert_equal %w[roger@example.com roger@work.example.com], @kept.identities.map(&:email_address).sort

    third = Contact.create!(name: "Roger P.", email_address: "roger.prova@example.com")
    third.subscribe %w[general], source: :site, **read
    Contact::Merge.new(@kept, third).call
    assert_equal "roger@work.example.com", @kept.reload.email_address, "both arrive, so the one that is kept decides"
  end

  test "the main address stays when the last word was to leave the newsletter" do
    read = Consent.question(:newsletter).to_consent
    @other.subscribe %w[general], source: :site, **read
    @kept.subscribe %w[general], source: :site, **read
    @kept.leave_newsletter because: :asked
    join

    assert_equal ["roger@example.com", []], [@kept.email_address, @kept.subjects]
  end

  test "a newsletter that ends with the last word of the other keeps the address where it arrived" do
    kept, other = %w[queda@example.com marxa@example.com].map { Contact.for(it, language: "ca") }
    [other, kept].each { it.subscriptions.create! subject: "general", source: "site" }
    travel 1.hour
    kept.leave_newsletter because: :asked
    Contact::Merge.new(kept, other).call

    assert_equal %w[marxa@example.com queda@example.com], kept.reload.subscriptions.map(&:left_address).sort
  end

  test "two families become one, and both keep the children" do
    @other.update! family: Family.new
    @other.family.children.create! name: "Nil Inventat"
    @kept.update! family: families(:patufet)
    join

    assert_equal 3, families(:patufet).children.count
    assert_equal 1, Family.count
    assert_empty Current.sensitive_reads, "nobody opened the children"
  end

  test "the only family of the two stays with its children" do
    @other.update! family: Family.new
    @other.family.children.create! name: "Nil Inventat"
    join

    assert_equal ["Nil Inventat"], @kept.family.children.map(&:name)
  end

  test "two adults of one family leave it as it is" do
    Contact::Merge.new(contacts(:merce), contacts(:jordi)).call

    assert_equal [contacts(:merce)], families(:patufet).contacts.to_a
    assert_equal 2, families(:patufet).children.count
  end

  test "everything that a contact has knows how to move" do
    associations = Contact.reflect_on_all_associations(:has_many)

    assert_equal %i[access_records bookings consents contact_messages conversations donations guest_notice_deliveries identities imported_records lesson_packs links_to_tasks newsletter_deliveries past_sales photo_refusals reimbursements subscriptions taught_packs], associations.map(&:name).sort
    assert_raises(ArgumentError) { Contact::Merge.new(@kept, Contact.find(@kept.id)) }
  end

  private

  def join
    Contact::Merge.new(@kept, @other).call
    @kept.reload
  end
end
