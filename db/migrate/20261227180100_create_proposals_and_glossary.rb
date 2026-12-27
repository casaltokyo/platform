class CreateProposalsAndGlossary < ActiveRecord::Migration[8.1]
  def change
    create_table :proposals, id: :string do |t|
      t.references :record, type: :string, polymorphic: true, null: false
      t.string :purpose, null: false
      t.string :version
      t.json :sent
      t.json :answer
      t.string :model
      t.string :provider
      t.string :decision
      t.references :decided_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :decided_at
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[state due_at]
    end

    create_table :assistant_calls, id: :string do |t|
      t.string :purpose, null: false
      t.string :kind, null: false
      t.string :model
      t.string :provider
      t.integer :input_tokens, null: false
      t.integer :output_tokens, null: false
      t.decimal :cost, precision: 12, scale: 8, null: false

      t.timestamps

      t.index :created_at
    end

    create_table :glossary_entries, id: :string do |t|
      t.string :catalan, null: false
      t.string :japanese, null: false
      t.string :note
      t.string :key, null: false
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index :key, unique: true
    end
  end
end
