class MakeGalleriesOfAlbums < ActiveRecord::Migration[8.1]
  def change
    change_table :albums do |t|
      t.references :activity, type: :string, foreign_key: true, index: {unique: true}
      t.string :photographer
      t.datetime :published_at
      t.references :published_by, type: :string, foreign_key: {to_table: :members}
    end

    change_table :photos do |t|
      t.boolean :in_gallery, null: false, default: false
      t.string :photographer
      t.datetime :published_at
      # What its web versions say. Nil when they have no logo.
      t.string :mark
    end

    change_table :photo_web_versions do |t|
      # Until all of them are made, visitors get those from before.
      t.boolean :waiting, null: false, default: false
      t.json :former_keys, null: false, default: []
      t.index %i[photo_id name waiting], unique: true
      t.remove_index column: %i[photo_id name], name: "index_photo_web_versions_on_photo_id_and_name", unique: true
    end

    change_column_null :photo_checks, :photo_id, true
    change_table :photo_checks do |t|
      # The identifier of a file, or the address of a video that is somewhere else.
      t.string :video
      t.index %i[activity_id video], unique: true
    end
  end
end
