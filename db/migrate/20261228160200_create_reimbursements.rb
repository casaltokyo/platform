class CreateReimbursements < ActiveRecord::Migration[8.1]
  def change
    create_table :reimbursements, id: :string do |t|
      t.references :contact, type: :string, foreign_key: true
      t.string :state, null: false, default: "pending"
      # What is said once it is paid, so that it stays when the contact goes. The name is encrypted.
      t.text :person
      t.integer :amount
      t.date :paid_on
      t.string :payment_method
      t.references :paid_by, type: :string, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index :contact_id, unique: true, where: "state = 'pending'", name: "index_pending_reimbursements_on_contact"
      t.index %i[state paid_on]
    end

    add_reference :expenses, :reimbursement, type: :string, foreign_key: true
  end
end
