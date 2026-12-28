class CreateTicketCodes < ActiveRecord::Migration[8.1]
  def change
    create_table :ticket_codes, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true, index: false
      t.string :code, null: false
      t.integer :price, null: false
      t.integer :uses, null: false
      t.string :note
      t.datetime :withdrawn_at
      t.references :added_by, type: :string, null: false, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[activity_id code], unique: true
    end

    add_reference :attendees, :ticket_code, type: :string, foreign_key: true
  end
end
