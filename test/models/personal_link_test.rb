require "test_helper"

class PersonalLinkTest < ActiveSupport::TestCase
  setup { @link = give "teacher_sheet" }

  test "a link opens its task, and no other" do
    other = give("photo_uploads")

    assert_equal @link, PersonalLink.open(@link.secret, task: "teacher_sheet")
    assert_nil PersonalLink.open(@link.secret, task: "photo_uploads")
    assert_nil PersonalLink.open(other.secret, task: "teacher_sheet")
    assert_nil PersonalLink.open(nil, task: "teacher_sheet")
  end

  test "a cancelled link stops at once, and says who cancelled it" do
    @link.cancel by: members(:bernat)

    assert_nil PersonalLink.open(@link.secret, task: "teacher_sheet")
    PersonalLink.find(@link.id).cancel by: members(:anna)
    assert_equal members(:bernat), @link.reload.cancelled_by
  end

  test "a link says which member made it" do
    Current.session = identities(:bernat).sessions.create!(opened_by: :email)

    assert_equal members(:bernat), PersonalLink.create!(task: "teacher_sheet", subject: members(:anna), person: "Dolors", expires_at: 1.day.from_now).added_by
  end

  test "a link stops at its end" do
    travel 23.hours
    assert_equal @link, PersonalLink.open(@link.secret, task: "teacher_sheet")

    travel 2.hours
    assert_nil PersonalLink.open(@link.secret, task: "teacher_sheet")
  end

  test "a link names one person and has an end" do
    [{person: ""}, {expires_at: nil}].each { |missing| assert_raises(ActiveRecord::RecordInvalid) { give "teacher_sheet", **missing } }
  end

  test "the secret is not in the database" do
    row = PersonalLink.connection.select_one("SELECT * FROM personal_links").values.join(" ")

    assert_includes row, @link.id
    assert_not_includes row, @link.secret
  end

  private

  def give(task, **)
    PersonalLink.create!(task:, subject: parts(:activities), person: "Dolors", expires_at: 1.day.from_now, added_by: members(:anna), **)
  end
end
