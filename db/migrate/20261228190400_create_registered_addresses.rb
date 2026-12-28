class CreateRegisteredAddresses < ActiveRecord::Migration[8.1]
  def change
    create_table :registered_addresses, id: :string do |t|
      t.string :purpose, null: false, default: "association", index: {unique: true}
      t.string :in_japanese, null: false
      t.string :in_latin_letters, null: false

      t.timestamps
    end
  end
end
