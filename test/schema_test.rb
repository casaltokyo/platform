require "test_helper"

class SchemaTest < ActiveSupport::TestCase
  INTERNAL = %w[ar_internal_metadata schema_migrations]
  UUID_V7 = /\A\h{8}-\h{4}-7\h{3}-[89ab]\h{3}-\h{12}\z/

  # A table that exists only inside a test, for what no table of the application shows yet.
  class Sample < ApplicationRecord
    self.table_name = "schema_test_samples"

    has_one_attached :picture
    has_rich_text :body
  end

  setup do
    @connection = ActiveRecord::Base.connection
    @tables = @connection.tables - INTERNAL
  end

  test "every primary key and every reference is a string" do
    assert_operator @tables.size, :>=, 4
    @tables.each { assert_empty wrong_columns(it), "#{it} has keys that are not strings" }
  end

  test "a wrong key or reference is noticed" do
    @connection.create_table(:wrong, id: :integer) { it.integer :child_id }
    @connection.create_join_table :children, :parents

    assert_equal %w[id child_id], wrong_columns("wrong")
    assert_equal %w[id child_id parent_id], wrong_columns("children_parents")
  end

  test "the schema leaves no table out" do
    schema = Rails.root.join("db/schema.rb").read

    assert_not_includes schema, "Could not dump table"
    assert_equal @tables.sort, schema.scan(/create_table "(\w+)"/).flatten.sort
  end

  test "every fixture has a version 7 identifier" do
    ids = @tables.flat_map { |table| @connection.select_values("SELECT id FROM #{@connection.quote_table_name table}") }

    assert_operator ids.size, :>=, 3
    ids.each { assert_match UUID_V7, it }
    assert_equal active_storage_blobs(:picture), action_text_rich_texts(:welcome).record
  end

  test "a new record has a version 7 identifier, and sorts after the fixtures" do
    blob = ActiveStorage::Blob.create_before_direct_upload! filename: "a.txt", byte_size: 1, checksum: "x"

    assert_match UUID_V7, blob.id
    assert_equal blob, ActiveStorage::Blob.last
  end

  test "200 records created in a row sort in the order of creation" do
    create_samples
    ids = Array.new(200) { Sample.create!.id }

    assert_equal ids, Sample.order(:id).ids
  end

  test "rows inserted in bulk need an identifier, and keep the version 7 one they are given" do
    create_samples
    now = Time.current
    assert_raises(ActiveRecord::NotNullViolation) { Sample.insert_all! [{created_at: now, updated_at: now}] }

    Sample.insert_all! Array.new(2) { {id: SecureRandom.uuid_v7(extra_timestamp_bits: 12), created_at: now, updated_at: now} }
    assert_equal 2, Sample.count
    Sample.ids.each { assert_match UUID_V7, it }
  end

  test "an attachment, a picture size and a rich text point back at their owner" do
    create_samples
    sample = Sample.create! body: "<p>Hola</p>", picture: file_fixture("picture.png").open
    size = sample.picture.variant(resize_to_limit: [10, 10]).processed

    assert_equal sample, ActiveStorage::Attachment.find_by!(name: "picture").record
    assert_equal sample, ActionText::RichText.find_by!(name: "body", record_type: Sample.name).record
    assert_equal sample.picture.blob, ActiveStorage::VariantRecord.sole.blob
    assert_equal ActiveStorage::VariantRecord.sole, size.image.attachment.record
    assert_equal 10, Vips::Image.new_from_buffer(size.download, "").width
  end

  private

  def create_samples
    @connection.create_table(:schema_test_samples, id: :string) { it.timestamps }
    Sample.reset_column_information
  end

  def wrong_columns(table)
    columns = @connection.columns(table).select { it.name == "id" || it.name.end_with?("_id") }
    wrong = columns.reject { it.type == :string }.map(&:name)
    (@connection.primary_key(table) == "id") ? wrong : ["id", *wrong].uniq
  end
end
