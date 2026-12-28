class AskForRefunds < ActiveRecord::Migration[8.1]
  def change
    create_table :refund_requests, id: :string do |t|
      t.references :booking, type: :string, null: false, foreign_key: true
      t.references :payment, type: :string, null: false, foreign_key: true
      t.integer :amount, null: false
      t.text :reason
      t.boolean :moved, null: false, default: false
      t.string :state, null: false, default: "waiting", index: true
      t.text :answer
      t.references :answered_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :answered_at
      t.boolean :test_data, null: false, default: false
      t.timestamps
    end

    change_table :refunds do |t|
      t.references :reimbursement, type: :string, foreign_key: true
      t.references :decided_by, type: :string, foreign_key: {to_table: :members}
      t.boolean :by_hand, null: false, default: false
      t.text :note
    end

    change_table :booking_messages do |t|
      t.references :refund, type: :string, foreign_key: true
      t.references :refund_request, type: :string, foreign_key: true
    end

    add_column :activities, :moved_at, :datetime
  end
end
