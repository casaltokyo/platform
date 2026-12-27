class CreatePersonalLinks < ActiveRecord::Migration[8.1]
  def change
    create_table :personal_links, id: :string do |t|
      t.string :task, null: false
      t.references :subject, polymorphic: true, type: :string, null: false
      t.string :person, null: false
      t.datetime :expires_at, null: false
      t.references :added_by, type: :string, null: false, foreign_key: {to_table: :members}
      t.references :cancelled_by, type: :string, foreign_key: {to_table: :members}
      t.datetime :cancelled_at
      t.boolean :test_data, null: false, default: false

      t.timestamps
    end
  end
end
