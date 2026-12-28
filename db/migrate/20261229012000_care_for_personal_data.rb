class CareForPersonalData < ActiveRecord::Migration[8.1]
  def change
    # Who paid, once nothing else says it.
    %i[payments refunds].each do |table|
      add_column table, :person, :string
      add_column table, :email_address, :string
    end
    # A refund of the next year outlives its payment.
    change_column_null :refunds, :payment_id, true

    # The proof that somebody asked for the newsletter outlives the contact.
    change_column_null :subscriptions, :contact_id, true
    change_column_null :consents, :contact_id, true
    add_column :subscriptions, :last_sent_at, :datetime

    change_column_null :access_records, :child_id, true
    add_reference :access_records, :attendee, type: :string, foreign_key: {on_delete: :cascade}

    change_column_null :photo_removals, :removed_by_id, true
    change_column_null :photo_senders, :name, true

    add_column :contacts, :asked_to_leave_at, :datetime

    create_table :contact_cleanups, id: :string do |t|
      t.integer :deleted, null: false
      t.timestamps
    end
  end
end
