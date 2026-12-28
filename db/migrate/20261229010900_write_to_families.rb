class WriteToFamilies < ActiveRecord::Migration[8.1]
  def change
    change_table :guest_notices do |t|
      t.references :term, type: :string, foreign_key: true
      t.index %i[term_id kind], unique: true, where: "sent_at IS NULL AND dismissed_at IS NULL", name: "index_guest_notices_on_what_waits_of_a_term"
    end
    change_column_null :guest_notices, :activity_id, true

    # Not unique: when two contacts are joined, each can have one of the same notice.
    add_reference :guest_notice_deliveries, :contact, type: :string, foreign_key: true
    change_column_null :guest_notice_deliveries, :booking_id, true

    add_column :contacts, :family_messages_stopped_at, :datetime

    create_table :personal_link_openings, id: :string do |t|
      t.references :personal_link, type: :string, null: false, foreign_key: true
      t.datetime :created_at, null: false
    end
  end
end
