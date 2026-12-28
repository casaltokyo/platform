class CreateGuestNotices < ActiveRecord::Migration[8.1]
  def change
    create_table :guest_notices, id: :string do |t|
      t.references :activity, type: :string, null: false, foreign_key: true
      t.string :kind, null: false
      t.text :body_ca
      t.text :body_ja
      t.json :facts_before
      t.json :facts_sent
      t.datetime :signed_up_from
      t.datetime :sent_at
      t.references :sent_by, type: :string, foreign_key: {to_table: :members}
      t.boolean :for_everybody, null: false, default: false
      t.datetime :dismissed_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
      t.index %i[activity_id kind], unique: true, where: "sent_at IS NULL AND dismissed_at IS NULL AND kind != 'message'", name: "index_guest_notices_on_what_waits"
    end

    create_table :guest_notice_batches, id: :string do |t|
      t.references :guest_notice, type: :string, null: false, foreign_key: true
      t.datetime :left_at
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at

      t.timestamps
      t.index %i[state due_at]
    end

    create_table :guest_notice_deliveries, id: :string do |t|
      t.references :guest_notice, type: :string, null: false, foreign_key: true, index: false
      t.references :batch, type: :string, null: false, foreign_key: {to_table: :guest_notice_batches}
      t.references :booking, type: :string, null: false, foreign_key: true
      t.string :state, null: false, default: "waiting"
      t.string :message_id
      t.integer :refusal

      t.timestamps
      t.index %i[guest_notice_id booking_id], unique: true
    end
  end
end
