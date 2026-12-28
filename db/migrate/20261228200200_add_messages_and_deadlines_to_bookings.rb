class AddMessagesAndDeadlinesToBookings < ActiveRecord::Migration[8.1]
  def change
    change_table :activities do |t|
      t.datetime :pay_until
      t.datetime :refund_until
    end
    change_table :bookings do |t|
      t.string :browser
      t.boolean :agreed_to_mail, null: false, default: false
    end
    add_column :consents, :proven, :boolean, null: false, default: true

    create_table :booking_messages, id: :string do |t|
      t.references :booking, type: :string, null: false, foreign_key: true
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
