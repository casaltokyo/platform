class CreateConversations < ActiveRecord::Migration[8.1]
  def change
    # What was typed in the form, until it is in the inbox or in the mail to the board.
    create_table :contact_messages, id: :string do |t|
      t.references :contact, type: :string, null: false, foreign_key: true
      t.string :email_address, null: false
      # Encrypted, like the names and texts below.
      t.text :name, null: false
      t.text :body, null: false
      t.string :language, null: false
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index %i[state due_at]
    end

    create_table :conversations, id: :string do |t|
      t.references :contact, type: :string, foreign_key: true
      t.references :member, type: :string, foreign_key: true
      t.string :email_address, null: false
      t.text :name
      t.text :subject
      t.string :language
      t.string :state, null: false, default: "waiting"
      t.datetime :late_from
      t.references :settled_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :settled_at
      t.datetime :last_message_at, null: false
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index :email_address
      t.index :last_message_at
      t.index %i[state member_id]
    end

    create_table :messages, id: :string do |t|
      t.references :conversation, type: :string, null: false, foreign_key: true
      t.references :member, type: :string, foreign_key: true
      t.string :kind, null: false
      t.text :body, null: false

      t.timestamps
    end

    # The mail of an answer.
    create_table :message_dispatches, id: :string do |t|
      t.references :message, type: :string, null: false, foreign_key: true, index: {unique: true}
      t.string :state, null: false, default: "pending"
      t.integer :attempts, null: false, default: 0
      t.datetime :due_at, null: false
      t.datetime :claimed_at

      t.timestamps

      t.index %i[state due_at]
    end
  end
end
