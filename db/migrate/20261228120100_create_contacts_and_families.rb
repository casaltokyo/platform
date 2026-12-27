class CreateContactsAndFamilies < ActiveRecord::Migration[8.1]
  def change
    create_table :families, id: :string do |t|
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :children, id: :string do |t|
      t.references :family, type: :string, null: false, foreign_key: true
      t.text :name, null: false
      t.text :birth_date
      t.text :allergies
      t.boolean :photos_allowed
      t.datetime :photos_answered_at
      t.integer :lock_version, null: false, default: 0
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :contacts, id: :string do |t|
      t.references :family, type: :string, foreign_key: true
      t.references :identity, type: :string, foreign_key: true, index: {unique: true}
      t.text :name
      t.text :phone
      t.string :language
      t.json :roles, null: false, default: []
      t.integer :lock_version, null: false, default: 0
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
    add_reference :identities, :contact, type: :string

    create_table :photo_refusals, id: :string do |t|
      t.references :contact, type: :string, foreign_key: true
      t.text :name, null: false
      t.string :email_address, index: true
      t.string :source, null: false
      t.references :added_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :lifted_at
      t.references :lifted_by, type: :string, foreign_key: {to_table: :members}
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end

    create_table :access_records, id: :string do |t|
      t.references :child, type: :string, null: false, foreign_key: true
      t.references :member, type: :string, foreign_key: true
      t.references :identity, type: :string, foreign_key: {on_delete: :nullify}
      t.references :personal_link, type: :string, foreign_key: {on_delete: :nullify}
      t.string :person
      t.boolean :exported, null: false, default: false

      t.timestamps
    end
  end
end
