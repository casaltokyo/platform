class CreateActivityFolders < ActiveRecord::Migration[8.1]
  def change
    create_table :activity_folders, id: :string do |t|
      t.references :activity, type: :string, foreign_key: true, index: {unique: true}
      t.string :drive_id
      # As we wrote it: somebody can have given it another one since.
      t.string :name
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
