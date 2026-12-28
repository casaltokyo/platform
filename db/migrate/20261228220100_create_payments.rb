class CreatePayments < ActiveRecord::Migration[8.1]
  def change
    create_table :payments, id: :string do |t|
      t.references :payable, polymorphic: true, type: :string, null: false
      t.integer :amount, null: false
      t.json :accepts, null: false
      t.string :way
      t.string :status, null: false, default: "starting"
      t.string :stripe_id, index: {unique: true}
      t.integer :refused_cards, null: false, default: 0
      t.datetime :received_at
      work_columns t
      t.timestamps
    end

    create_table :payment_fees, id: :string do |t|
      t.references :payment, type: :string, null: false, foreign_key: true, index: {unique: true}
      t.integer :amount
      work_columns t
      t.timestamps
    end

    create_table :refunds, id: :string do |t|
      t.references :payment, type: :string, null: false, foreign_key: true
      t.integer :amount, null: false
      t.string :reason, null: false
      t.string :stripe_id, index: {unique: true}
      t.datetime :refunded_at
      work_columns t
      t.timestamps
    end
  end

  private

  def work_columns(table)
    table.string :state, null: false, default: "pending"
    table.integer :attempts, null: false, default: 0
    table.datetime :due_at, null: false
    table.datetime :claimed_at
    table.boolean :test_data, null: false, default: false
    table.index %i[state due_at]
  end
end
