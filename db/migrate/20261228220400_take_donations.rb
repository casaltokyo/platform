class TakeDonations < ActiveRecord::Migration[8.1]
  def change
    create_table :donations, id: :string do |t|
      t.references :contact, type: :string, foreign_key: true
      t.integer :amount, null: false
      t.text :name
      t.string :email_address
      t.string :language, null: false
      t.boolean :test_data, null: false, default: false
      t.timestamps
    end

    create_table :donation_messages, id: :string do |t|
      t.references :donation, type: :string, null: false, foreign_key: true
      t.references :refund, type: :string, foreign_key: true
      t.string :kind, null: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.timestamps
      t.index %i[state due_at]
    end
  end
end
