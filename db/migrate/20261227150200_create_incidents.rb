class CreateIncidents < ActiveRecord::Migration[8.1]
  def change
    create_table :incidents, id: :string do |t|
      t.string :key, null: false
      t.string :kind, null: false
      t.text :reason, null: false
      t.integer :times, null: false, default: 0
      t.references :record, polymorphic: true, type: :string
      t.json :job
      t.datetime :retried_at
      t.datetime :closed_at

      t.timestamps

      t.index :key, unique: true, where: "closed_at IS NULL", name: "index_unsolved_incidents_on_key"
    end
  end
end
