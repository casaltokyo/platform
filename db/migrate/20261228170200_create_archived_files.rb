class CreateArchivedFiles < ActiveRecord::Migration[8.1]
  def change
    create_table :archived_files, id: :string do |t|
      t.string :outside_id, null: false
      t.string :name, null: false
      t.string :folder
      t.integer :byte_size, null: false
      t.boolean :test_data, null: false, default: false

      t.timestamps
      t.index :outside_id, unique: true
    end
  end
end
