class LetMailIntoConversations < ActiveRecord::Migration[8.1]
  def change
    change_table :messages, bulk: true do |t|
      # Of whoever wrote it, when it is not the person of the conversation. The name is encrypted.
      t.string :email_address
      t.text :name
      t.string :mail_id

      t.index :mail_id
    end
  end
end
