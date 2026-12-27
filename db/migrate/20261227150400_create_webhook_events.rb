class CreateWebhookEvents < ActiveRecord::Migration[8.1]
  def change
    create_table :webhook_events, id: :string do |t|
      t.string :source, null: false
      t.string :outside_id, null: false
      t.text :payload
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at

      t.timestamps

      t.index [:source, :outside_id], unique: true
      t.index [:state, :due_at]
    end
  end
end
