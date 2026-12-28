class CreatePhotoRemovals < ActiveRecord::Migration[8.1]
  def change
    create_table :photo_removals, id: :string do |t|
      t.string :album_name, null: false
      t.references :removed_by, type: :string, null: false, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false
      t.timestamps
    end

    add_reference :social_drafts, :photo_removal, type: :string, foreign_key: true
  end
end
