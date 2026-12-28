require "test_helper"

class ImportedRecordTest < ActiveSupport::TestCase
  test "what is deleted here keeps its row, without anything of the text" do
    row = imported_records(:notice)
    posts(:only_catalan).destroy!

    assert_equal [true, nil, nil, nil], row.reload.then { [it.deleted?, it.record, it.theirs, it.notes] }
    assert_empty ImportedRecord.to_look_at
  end
end
