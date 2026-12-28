require "test_helper"

class RehearsalTest < ActiveSupport::TestCase
  test "it fills an empty platform with invented people, whose data and file can be counted" do
    [Contact, Member].each { it.update_all test_data: true }
    before = counts
    real = -> { [Contact, Member, Family, Child, Activity].sum { it.where(test_data: false).count } }
    assert_no_difference(real) { Rehearsal.fill }

    grown = counts.select { |line, count| count > before.fetch(line) }.keys
    assert_empty [*%w[members contacts families children activities editions active_storage_blobs].map { "table #{it}" }, "children whose name can be read"] - grown
  end

  test "it writes nothing where somebody is real" do
    assert_no_difference(-> { ActiveStorage::Blob.count }) { assert_raises(Rehearsal::RealPeople) { Rehearsal.fill } }
  end

  test "a name that the key cannot read stops the count, and a file that is gone shows" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("a"), filename: "a.txt")
    whole = Rehearsal.files.first[/\d+/].to_i
    waiting = Rehearsal.files.last[/\d+/].to_i
    StoredFile.where(key: blob.key).update_all state: "done"
    assert_equal waiting - 1, Rehearsal.files.last[/\d+/].to_i
    File.delete blob.service.path_for(blob.key)
    assert_equal whole - 1, Rehearsal.files.first[/\d+/].to_i

    Child.connection.execute "UPDATE children SET name = '{\"p\":\"AAAA\",\"h\":{\"iv\":\"AAAAAAAAAAAAAAAA\",\"at\":\"AAAAAAAAAAAAAAAAAAAAAA==\"}}'"
    assert_raises(ActiveRecord::Encryption::Errors::Decryption) { Rehearsal.count }
  end

  private

  def counts = Rehearsal.count.to_h { |line| line.rpartition(": ").then { |name, _, number| [name, number.to_i] } }
end
