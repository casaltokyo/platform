class CreatePagesPostsAndAddresses < ActiveRecord::Migration[8.1]
  def change
    create_table :pages, id: :string do |t|
      t.string :purpose
      t.datetime :hidden_at
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index :purpose, unique: true
    end

    create_table :posts, id: :string do |t|
      t.string :author
      t.datetime :published_at
      t.datetime :hidden_at
      t.boolean :test_data, null: false, default: false

      t.timestamps

      t.index :published_at
    end

    create_table :addresses, id: :string do |t|
      t.string :path, null: false
      t.string :kind, null: false
      t.references :owner, polymorphic: true, type: :string
      t.string :place

      t.timestamps

      t.index :path, unique: true
      t.index %i[owner_type owner_id], unique: true, where: "kind = 'current'", name: "index_current_addresses_on_owner"
    end

    create_table :menu_entries, id: :string do |t|
      t.string :area, null: false
      t.references :parent, type: :string, foreign_key: {to_table: :menu_entries}
      t.integer :position, null: false
      t.string :name_ca, null: false
      t.string :name_ja, null: false
      t.string :link
      t.datetime :reachable_from
      t.datetime :hidden_at

      t.timestamps
    end
  end
end
