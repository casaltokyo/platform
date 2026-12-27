class CreateEdgePurgesAndRequests < ActiveRecord::Migration[8.1]
  def change
    create_table :edge_purges, id: :string do |t|
      t.string :tag, null: false
      t.string :reason, null: false
      t.datetime :due_at, null: false
      t.timestamps
      t.index %i[due_at]
      t.index %i[tag reason due_at]
    end

    create_table :edge_requests, id: :string do |t|
      t.json :tags, null: false
      t.boolean :by_clock, null: false, default: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.timestamps
      t.index %i[state due_at]
    end
  end
end
