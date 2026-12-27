class GiveBlocksAPlaceAndSettings < ActiveRecord::Migration[8.1]
  def change
    change_table :blocks do |t|
      t.string :parent_id
      t.integer :column
      t.json :settings, null: false, default: {}
    end

    add_reference :posts, :poster, type: :string, foreign_key: {to_table: :photos, on_delete: :nullify}

    create_table :site_files, id: :string do |t|
      t.string :key, null: false
      t.string :name, null: false
      t.string :content_type, null: false
      t.integer :byte_size, null: false
      t.datetime :ready_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
