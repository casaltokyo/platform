# No server has files yet, so no row is carried over.
class ReplacePublicFilesWithStoredFiles < ActiveRecord::Migration[8.1]
  def change
    drop_table :public_files, id: :string do |t|
      t.string :key, null: false, index: {unique: true}
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.datetime :removed_at
      t.string :failed_for

      t.timestamps

      t.index %i[state due_at]
    end

    create_table :stored_files, id: :string do |t|
      t.string :key, null: false, index: {unique: true}
      t.string :store, null: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.datetime :removed_at
      t.string :failed_for

      t.timestamps

      t.index %i[state due_at]
    end

    remove_column :photos, :ready_at, :datetime
  end
end
