class LetMembersAddGuests < ActiveRecord::Migration[8.1]
  def change
    add_reference :bookings, :added_by, type: :string, foreign_key: {to_table: :members}

    create_table :guest_exports, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true
      t.references :member, type: :string, null: false, foreign_key: true
      t.integer :people, null: false
      t.boolean :with_allergies, null: false

      t.timestamps
    end
  end
end
