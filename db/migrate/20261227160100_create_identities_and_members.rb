class CreateIdentitiesAndMembers < ActiveRecord::Migration[8.1]
  def change
    create_table :identities, id: :string do |t|
      t.string :email_address, null: false, index: {unique: true}
      t.datetime :passkey_offered_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :members, id: :string do |t|
      t.references :identity, type: :string, null: false, foreign_key: true, index: {unique: true, where: "removed_at IS NULL", name: "index_current_members_on_identity"}
      t.string :name, null: false
      t.references :added_by, type: :string, foreign_key: {to_table: :members}
      t.references :removed_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :removed_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
