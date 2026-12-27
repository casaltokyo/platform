class CreateImportedRecords < ActiveRecord::Migration[8.1]
  def change
    create_table :imported_records, id: :string do |t|
      t.string :source, null: false
      t.string :outside_id, null: false
      t.references :record, polymorphic: true, type: :string
      t.string :language
      t.string :text_digest
      t.string :settings_digest
      t.string :reading
      t.json :theirs
      t.json :notes
      t.datetime :deleted_at
      t.boolean :test_data, null: false, default: false
      t.timestamps

      t.index %i[source outside_id], unique: true
    end
  end
end
