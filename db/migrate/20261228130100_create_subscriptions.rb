class CreateSubscriptions < ActiveRecord::Migration[8.1]
  def change
    create_table :subscription_requests, id: :string do |t|
      t.string :email_address, null: false, index: true
      t.string :language, null: false
      t.references :edition, type: :string, null: false, foreign_key: true
      t.references :policy_edition, type: :string, null: false, foreign_key: {to_table: :editions}
      t.datetime :confirmed_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :subscriptions, id: :string do |t|
      t.references :contact, type: :string, null: false, foreign_key: true
      t.references :consent, type: :string, foreign_key: true
      t.string :subject, null: false
      t.string :source, null: false
      t.datetime :left_at
      t.string :left_because
      t.boolean :test_data, null: false, default: false

      t.timestamps
      t.index [:subject, :left_at]
    end
  end
end
