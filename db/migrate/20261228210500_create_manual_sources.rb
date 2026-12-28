class CreateManualSources < ActiveRecord::Migration[8.1]
  def change
    create_table :manual_sources, id: :string do |t|
      t.references :manual, type: :string, null: false, foreign_key: true
      t.string :file_kind, null: false
      t.string :file_id, null: false
      t.string :name
      t.json :tabs, null: false, default: []
      t.json :picked, null: false, default: []
      t.text :text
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
