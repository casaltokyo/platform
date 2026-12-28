class CreateSuppressionUpdates < ActiveRecord::Migration[8.1]
  def change
    create_table :suppression_updates, id: :string do |t|
      t.references :identity, type: :string, null: false, foreign_key: true
      t.string :subject, null: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at

      t.timestamps
      t.index [:state, :due_at]
    end
  end
end
