class KeepTheAddressThatLeft < ActiveRecord::Migration[8.1]
  def change
    add_column :subscriptions, :left_address, :string
    up_only do
      execute <<~SQL
        UPDATE subscriptions
        SET left_address = (SELECT identities.email_address FROM contacts JOIN identities ON identities.id = contacts.identity_id WHERE contacts.id = subscriptions.contact_id)
        WHERE left_at IS NOT NULL
      SQL
    end
  end
end
