class CreatePhotoUploads < ActiveRecord::Migration[8.1]
  def change
    create_table :photo_senders, id: :string do |t|
      t.references :personal_link, type: :string, foreign_key: true
      t.string :name, null: false
      t.boolean :test_data, null: false, default: false
      t.timestamps
    end

    create_table :photo_uploads, id: :string do |t|
      t.references :photo_sender, type: :string, null: false, foreign_key: true
      # Without one the photo is gone, and its copy in Drive has to go too.
      t.references :photo, type: :string, foreign_key: true, index: {unique: true}
      t.references :folder, type: :string, null: false, foreign_key: {to_table: :activity_folders}
      t.integer :byte_size, null: false
      t.string :drive_id
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.boolean :test_data, null: false, default: false
      t.timestamps
      t.index %i[state due_at]
    end
  end
end
