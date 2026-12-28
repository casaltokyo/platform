class CreateDiscordAccounts < ActiveRecord::Migration[8.1]
  def change
    create_table :discord_accounts, id: :string do |t|
      t.references :member, type: :string, null: false, foreign_key: true, index: {unique: true}
      t.string :outside_id, null: false, index: {unique: true}
      t.string :name, null: false

      t.timestamps
    end

    create_table :discord_link_codes, id: :string do |t|
      t.references :member, type: :string, null: false, foreign_key: true

      t.timestamps
    end

    create_table :discord_receipts, id: :string do |t|
      t.references :member, type: :string, null: false, foreign_key: true
      t.references :expense, type: :string, foreign_key: {on_delete: :nullify}
      t.string :outside_id, null: false, index: {unique: true}
      t.string :filename, null: false
      t.text :url
      t.text :reply_token
      t.datetime :sent_at, null: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at

      t.timestamps
      t.index %i[state due_at]
    end
  end
end
