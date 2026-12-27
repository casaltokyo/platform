class CreateAlbumsAndPhotos < ActiveRecord::Migration[8.1]
  def change
    create_table :albums, id: :string do |t|
      t.string :name, null: false
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :photos, id: :string do |t|
      t.references :album, type: :string, null: false, foreign_key: true
      t.string :description_ca
      t.string :description_ja
      t.integer :width, null: false
      t.integer :height, null: false
      t.datetime :held_at
      t.datetime :ready_at
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[state due_at]
    end

    create_table :photo_web_versions, id: :string do |t|
      t.references :photo, type: :string, null: false, foreign_key: true, index: false
      t.string :name, null: false
      t.string :key, null: false
      t.integer :width, null: false
      t.integer :height, null: false

      t.timestamps

      t.index %i[photo_id name], unique: true
    end
  end
end
