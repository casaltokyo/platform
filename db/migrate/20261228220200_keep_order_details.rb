class KeepOrderDetails < ActiveRecord::Migration[8.1]
  def change
    add_reference :booking_messages, :payment, type: :string, foreign_key: true
    add_reference :payments, :received_by, type: :string, foreign_key: {to_table: :members}
  end
end
